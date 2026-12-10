import Foundation
import Testing
@testable import MinerCore

private let remoteMiner = ConnectionSettings(isRemote: true, serverURL: "https://miner.example.com:8443", apiKey: "saved-key")
private let localMiner = ConnectionSettings(isRemote: false, serverURL: nil, apiKey: nil)

private func applied(_ request: [String: Any], to current: ConnectionSettings = remoteMiner) throws -> ConnectionSettings {
    try current.applying(request).get()
}

/// Decodes the `key` query parameter the way the miner (yarl) and the dashboard (URLSearchParams) do.
private func formDecodedKey(_ url: URL?) -> String? {
    guard let query = url.flatMap({ URLComponents(url: $0, resolvingAgainstBaseURL: false) })?.percentEncodedQuery else {
        return nil
    }
    for pair in query.split(separator: "&") {
        let parts = pair.split(separator: "=", maxSplits: 1).map(String.init)
        if parts.first == "key" {
            return parts.count > 1 ? parts[1].replacingOccurrences(of: "+", with: " ").removingPercentEncoding : ""
        }
    }
    return nil
}

@Suite("Connection settings from the dashboard")
struct ConnectionChangeTests {
    @Test("Remote mode rejects a missing, blank, or non-http(s) server URL",
          arguments: [nil, "", "   ", "not a url", "ftp://miner.example.com", "http://", "http://:23432", "file:///etc/passwd", "miner.example.com:23432"])
    func remoteRejectsInvalidURL(serverURL: String?) {
        var request: [String: Any] = ["mode": "remote", "apiKey": "new-key"]
        request["serverURL"] = serverURL
        let result = localMiner.applying(request)
        #expect(throws: ConnectionSettingsError.invalidServerURL) { try result.get() }
    }

    @Test("A missing or unknown mode is rejected", arguments: [nil, "cloud", "REMOTE"])
    func rejectsUnknownMode(mode: String?) {
        var request: [String: Any] = ["serverURL": "https://miner.example.com"]
        request["mode"] = mode
        #expect(throws: ConnectionSettingsError.invalidMode) { try remoteMiner.applying(request).get() }
    }

    @Test("Remote mode saves the trimmed server URL")
    func remoteSavesTrimmedURL() throws {
        let updated = try applied(["mode": "remote", "serverURL": "  http://100.64.0.7:23432 \n"], to: localMiner)
        #expect(updated.isRemote)
        #expect(updated.serverURL == "http://100.64.0.7:23432")
        #expect(updated.effectiveURL.absoluteString == "http://100.64.0.7:23432")
    }

    @Test("Local mode always targets 127.0.0.1:23432, ignoring any submitted URL")
    func localForcesLocalDaemon() throws {
        let updated = try applied(["mode": "local", "serverURL": "https://evil.example.com"])
        #expect(!updated.isRemote)
        #expect(updated.effectiveURL.absoluteString == "http://127.0.0.1:23432")
    }

    @Test("An absent API key keeps the saved key")
    func absentKeyKeepsSavedKey() throws {
        let updated = try applied(["mode": "remote", "serverURL": "https://other.example.com"])
        #expect(updated.apiKey == "saved-key")
    }

    @Test("An empty API key removes the saved key")
    func emptyKeyClearsSavedKey() throws {
        let updated = try applied(["mode": "remote", "serverURL": "https://miner.example.com:8443", "apiKey": ""])
        #expect(updated.apiKey.isEmpty)
        #expect(updated.authorizationHeader == nil)
    }

    @Test("A new API key replaces the saved key, trimmed")
    func newKeyReplacesSavedKey() throws {
        let updated = try applied(["mode": "remote", "serverURL": "https://miner.example.com:8443", "apiKey": "  fresh-key \n"])
        #expect(updated.apiKey == "fresh-key")
        #expect(updated.authorizationHeader == "Bearer fresh-key")
    }
}

@Suite("Native connection dialog")
struct ConnectionDialogTests {
    @Test("Saving Local in the dialog targets the local daemon even if the remote URL is still in the field")
    func dialogLocalForcesLocalDaemon() {
        let saved = ConnectionSettings.fromConnectionDialog(remote: false, serverURL: "https://miner.example.com", apiKey: "")
        #expect(!saved.isRemote)
        #expect(saved.effectiveURL.absoluteString == "http://127.0.0.1:23432")
    }

    @Test("Saving with an empty key field removes the key; a filled field is trimmed")
    func dialogKeyField() {
        #expect(ConnectionSettings.fromConnectionDialog(remote: true, serverURL: "https://m.example.com", apiKey: "  ").apiKey.isEmpty)
        #expect(ConnectionSettings.fromConnectionDialog(remote: true, serverURL: "https://m.example.com", apiKey: " k ").apiKey == "k")
    }
}

@Suite("Miner URLs")
struct MinerURLTests {
    @Test("No saved server URL means the local daemon")
    func defaultsToLocalDaemon() {
        #expect(localMiner.effectiveURL.absoluteString == "http://127.0.0.1:23432")
        #expect(ConnectionSettings(isRemote: false, serverURL: "", apiKey: "").effectiveURL.absoluteString == "http://127.0.0.1:23432")
    }

    @Test("A saved URL without a scheme is reached over http")
    func schemelessURLUsesHTTP() {
        let settings = ConnectionSettings(isRemote: true, serverURL: " vps.example.com:23432 ", apiKey: nil)
        #expect(settings.effectiveURL.absoluteString == "http://vps.example.com:23432")
    }

    @Test("The dashboard URL carries the saved key in the `key` query")
    func dashboardURLCarriesKey() {
        #expect(remoteMiner.dashboardURL.absoluteString == "https://miner.example.com:8443?key=saved-key")
        #expect(localMiner.dashboardURL.absoluteString == "http://127.0.0.1:23432")
    }

    @Test("The WebSocket URL is /ws over ws or wss and carries the saved key")
    func webSocketURL() {
        #expect(remoteMiner.webSocketURL?.absoluteString == "wss://miner.example.com:8443/ws?key=saved-key")
        #expect(localMiner.webSocketURL?.absoluteString == "ws://127.0.0.1:23432/ws")
    }

    @Test("REST endpoints are resolved against the miner and authenticated with a Bearer header")
    func restEndpoints() {
        #expect(remoteMiner.apiURL("/api/status")?.absoluteString == "https://miner.example.com:8443/api/status")
        #expect(remoteMiner.authorizationHeader == "Bearer saved-key")
        #expect(localMiner.authorizationHeader == nil)
    }

    @Test("Keys with URL delimiters reach the miner intact", arguments: ["a&b=c", "k#frag?x", "with space"])
    func delimiterKeysRoundTrip(key: String) {
        let settings = ConnectionSettings(isRemote: true, serverURL: "https://miner.example.com", apiKey: key)
        #expect(formDecodedKey(settings.dashboardURL) == key)
        #expect(formDecodedKey(settings.webSocketURL) == key)
    }

    @Test("Keys containing '+' (e.g. base64-generated) reach the miner intact")
    func plusKeysRoundTrip() {
        let settings = ConnectionSettings(isRemote: true, serverURL: "https://miner.example.com", apiKey: "q1w+e2/r3==")
        #expect(formDecodedKey(settings.dashboardURL) == "q1w+e2/r3==")
        #expect(formDecodedKey(settings.webSocketURL) == "q1w+e2/r3==")
    }

    @Test("Window title shows the remote host, or Local")
    func windowModeText() {
        #expect(remoteMiner.windowModeText == "Remote [miner.example.com]")
        #expect(localMiner.windowModeText == "Local")
    }
}

@Suite("Settings bridge origin check")
struct MinerOriginTests {
    @Test("Pages from the configured miner are trusted regardless of path or query",
          arguments: ["https://miner.example.com:8443", "https://miner.example.com:8443/?key=saved-key", "https://miner.example.com:8443/index.html#settings"])
    func acceptsMinerPages(url: String) {
        #expect(remoteMiner.isMinerOrigin(URL(string: url)))
    }

    @Test("Other hosts, ports, and schemes are rejected",
          arguments: ["https://evil.example.com:8443", "https://miner.example.com:9443", "http://miner.example.com:8443",
                      "https://miner.example.com", "https://miner.example.com.evil.net:8443", "about:blank"])
    func rejectsOtherOrigins(url: String) {
        #expect(!remoteMiner.isMinerOrigin(URL(string: url)))
    }

    @Test("A frame without a URL is rejected")
    func rejectsMissingURL() {
        #expect(!localMiner.isMinerOrigin(nil))
    }
}

@Suite("Direct route")
struct DirectRouteTests {
    private let miner = ConnectionSettings(isRemote: true, serverURL: "https://drops.example.com", apiKey: "k",
                                           directURL: "http://100.64.0.9:23432/")

    @Test("The server URL is used until the direct route is confirmed")
    func serverUntilConfirmed() {
        #expect(miner.effectiveURL.absoluteString == "https://drops.example.com")
        #expect(miner.directProbeURL?.absoluteString == "http://100.64.0.9:23432/api/status")
        #expect(miner.windowModeText == "Remote [drops.example.com]")
    }

    @Test("A confirmed direct route drives every miner URL")
    func directDrivesURLs() {
        var direct = miner
        direct.usingDirect = true
        #expect(direct.effectiveURL.absoluteString == "http://100.64.0.9:23432")
        #expect(direct.apiURL("/api/status")?.absoluteString == "http://100.64.0.9:23432/api/status")
        #expect(direct.dashboardURL.absoluteString == "http://100.64.0.9:23432?key=k")
        #expect(direct.webSocketURL?.absoluteString == "ws://100.64.0.9:23432/ws?key=k")
        #expect(direct.isMinerOrigin(URL(string: "http://100.64.0.9:23432/?key=k")))
        #expect(!direct.isMinerOrigin(URL(string: "https://drops.example.com")))
        #expect(direct.windowModeText == "Direct [100.64.0.9]")
    }

    @Test("Local mode and an empty or invalid direct URL never use a direct route",
          arguments: ["", "   ", "not a url", "ftp://100.64.0.9"])
    func noDirectRoute(directURL: String) {
        let settings = ConnectionSettings(isRemote: true, serverURL: "https://drops.example.com", apiKey: nil,
                                          directURL: directURL, usingDirect: true)
        #expect(settings.directProbeURL == nil)
        #expect(settings.effectiveURL.absoluteString == "https://drops.example.com")
        let local = ConnectionSettings(isRemote: false, serverURL: nil, apiKey: nil, directURL: "http://100.64.0.9:23432", usingDirect: true)
        #expect(local.directProbeURL == nil)
        #expect(local.effectiveURL.absoluteString == "http://127.0.0.1:23432")
    }

    @Test("The Settings page saves, keeps, or clears the direct URL and resets the route")
    func settingsPage() throws {
        var current = miner
        current.usingDirect = true
        let kept = try current.applying(["mode": "remote", "serverURL": "https://drops.example.com"]).get()
        #expect(kept.directURL == "http://100.64.0.9:23432")
        #expect(!kept.usingDirect)
        let changed = try current.applying(["mode": "remote", "serverURL": "https://drops.example.com", "directURL": " http://motoz2.example.ts.net:23432/ "]).get()
        #expect(changed.directURL == "http://motoz2.example.ts.net:23432")
        let cleared = try current.applying(["mode": "remote", "serverURL": "https://drops.example.com", "directURL": ""]).get()
        #expect(cleared.directURL.isEmpty)
        #expect(throws: ConnectionSettingsError.invalidDirectURL) {
            try current.applying(["mode": "remote", "serverURL": "https://drops.example.com", "directURL": "ftp://x"]).get()
        }
    }

    @Test("The dialog keeps a valid direct URL and drops an invalid one")
    func dialog() {
        #expect(ConnectionSettings.fromConnectionDialog(remote: true, serverURL: "https://d.example.com", apiKey: "",
                                                        directURL: " http://100.64.0.9:23432 ").directURL == "http://100.64.0.9:23432")
        #expect(ConnectionSettings.fromConnectionDialog(remote: true, serverURL: "https://d.example.com", apiKey: "",
                                                        directURL: "nope").directURL.isEmpty)
    }
}

@Suite("Local fallback")
struct LocalFallbackTests {
    private let remote = ConnectionSettings(isRemote: true, serverURL: "https://drops.example.com", apiKey: "k",
                                            directURL: "http://100.64.0.9:23432")

    @Test("Switching to local keeps the remote server, key and direct URL")
    func localKeepsRemote() throws {
        for local in [try remote.applying(["mode": "local"]).get(), try #require(remote.switching(toRemote: false))] {
            #expect(local.effectiveURL.absoluteString == "http://127.0.0.1:23432")
            #expect(local.windowModeText == "Local")
            #expect(local.savedRemoteURL?.absoluteString == "https://drops.example.com")
            #expect(local.apiKey == "k")
            #expect(local.directURL == "http://100.64.0.9:23432")
            #expect(local.directBaseURL == nil)
        }
    }

    @Test("Switching back to remote restores the saved server")
    func backToRemote() throws {
        let local = try #require(remote.switching(toRemote: false))
        let back = try #require(local.switching(toRemote: true))
        #expect(back.effectiveURL.absoluteString == "https://drops.example.com")
        #expect(back.directBaseURL?.absoluteString == "http://100.64.0.9:23432")
        #expect(!back.usingDirect)
    }

    @Test("There is no remote to switch to without a saved server URL")
    func noSavedRemote() {
        let fresh = ConnectionSettings(isRemote: false, serverURL: nil, apiKey: nil)
        #expect(fresh.savedRemoteURL == nil)
        #expect(fresh.switching(toRemote: true) == nil)
    }

    @Test("The dialog keeps the typed server URL when saving local mode")
    func dialogKeepsURL() {
        let saved = ConnectionSettings.fromConnectionDialog(remote: false, serverURL: " https://drops.example.com ", apiKey: "")
        #expect(saved.effectiveURL.absoluteString == "http://127.0.0.1:23432")
        #expect(saved.savedRemoteURL?.absoluteString == "https://drops.example.com")
    }

    @Test("Local fallback labels the window and exposes a remote recovery probe")
    func fallbackLabelAndProbe() throws {
        let local = try #require(remote.switching(toRemote: false))
        #expect(local.windowModeText == "Local")
        #expect(local.windowModeText(localFallback: true) == "Local [fallback]")
        #expect(remote.windowModeText(localFallback: true) == "Local [fallback]")
        #expect(remote.remoteRecoveryProbeURL?.absoluteString == "http://100.64.0.9:23432/api/status")
        #expect(local.remoteRecoveryProbeURL?.absoluteString == "http://100.64.0.9:23432/api/status")
        let noDirect = ConnectionSettings(isRemote: true, serverURL: "https://drops.example.com", apiKey: "k")
        #expect(noDirect.remoteRecoveryProbeURL?.absoluteString == "https://drops.example.com/api/status")
        let fresh = ConnectionSettings(isRemote: false, serverURL: nil, apiKey: nil)
        #expect(fresh.remoteRecoveryProbeURL == nil)
    }
}
