import Foundation

/// Where the app finds its miner: the local daemon or a remote server, plus the optional API key.
/// `serverURL` is the raw stored value; `effectiveURL` is what the app actually talks to.
/// A remote miner may also have a `directURL` (for example its Tailscale address) that the app tries
/// first; `usingDirect` records whether the last reachability check picked it. It is not saved.
struct ConnectionSettings: Equatable {
    static let localServerURL = "http://127.0.0.1:23432"

    var isRemote: Bool
    var serverURL: String
    var apiKey: String
    var directURL: String
    var usingDirect: Bool

    init(isRemote: Bool, serverURL: String?, apiKey: String?, directURL: String? = nil, usingDirect: Bool = false) {
        self.isRemote = isRemote
        let stored = serverURL ?? ""
        self.serverURL = stored.isEmpty ? ConnectionSettings.localServerURL : stored
        self.apiKey = apiKey ?? ""
        var direct = (directURL ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        while direct.hasSuffix("/") { direct.removeLast() }
        self.directURL = direct
        self.usingDirect = usingDirect
    }

    /// The saved server URL, ignoring any direct route. Local mode always uses the local daemon.
    var serverBaseURL: URL {
        let fallback = URL(string: ConnectionSettings.localServerURL)!
        guard isRemote else { return fallback }
        let trimmed = serverURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://") {
            return URL(string: trimmed) ?? fallback
        }
        return URL(string: "http://\(trimmed)") ?? fallback
    }

    /// The remote server kept while in local mode, so the app can switch back to it.
    var savedRemoteURL: URL? {
        guard let url = Self.validHTTPURL(serverURL), url.absoluteString != ConnectionSettings.localServerURL else { return nil }
        return url
    }

    /// The same settings in the other mode, for the offline page's fallback buttons.
    /// Returns nil when switching to remote without a saved remote server.
    func switching(toRemote remote: Bool) -> ConnectionSettings? {
        if remote && savedRemoteURL == nil { return nil }
        var updated = self
        updated.isRemote = remote
        updated.usingDirect = false
        return updated
    }

    /// The direct route to try first, when a remote miner has a valid one saved.
    var directBaseURL: URL? {
        guard isRemote else { return nil }
        return Self.validHTTPURL(directURL)
    }

    /// `/api/status` on the direct route, used to check whether it answers.
    var directProbeURL: URL? {
        directBaseURL.flatMap { URL(string: "\($0.absoluteString)/api/status") }
    }

    var effectiveURL: URL {
        if usingDirect, let direct = directBaseURL { return direct }
        return serverBaseURL
    }

    private static func validHTTPURL(_ raw: String) -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let parsed = URL(string: trimmed), ["http", "https"].contains(parsed.scheme ?? ""),
              let host = parsed.host, !host.isEmpty else { return nil }
        return parsed
    }

    /// `Authorization` header value for REST requests, when a key is saved.
    var authorizationHeader: String? {
        apiKey.isEmpty ? nil : "Bearer \(apiKey)"
    }

    /// Dashboard page URL; the key rides in the `key` query so the page's own API calls authenticate.
    var dashboardURL: URL {
        let base = effectiveURL
        guard !apiKey.isEmpty else { return base }
        var comps = URLComponents(url: base, resolvingAgainstBaseURL: false)
        var items = comps?.percentEncodedQueryItems ?? []
        items.append(Self.encodedKeyItem(apiKey))
        comps?.percentEncodedQueryItems = items
        return comps?.url ?? base
    }

    /// Live status WebSocket (`/ws`), `wss` for an https miner.
    var webSocketURL: URL? {
        let base = effectiveURL
        var comps = URLComponents(url: base, resolvingAgainstBaseURL: false)
        comps?.scheme = (base.scheme == "https") ? "wss" : "ws"
        comps?.path = "/ws"
        if !apiKey.isEmpty {
            comps?.percentEncodedQueryItems = [Self.encodedKeyItem(apiKey)]
        }
        return comps?.url
    }

    /// URLComponents leaves '+' unescaped, but servers and URLSearchParams decode it as a space.
    private static func encodedKeyItem(_ key: String) -> URLQueryItem {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "+&=#")
        return URLQueryItem(name: "key", value: key.addingPercentEncoding(withAllowedCharacters: allowed) ?? key)
    }

    /// REST endpoint such as `/api/status` on the miner.
    func apiURL(_ endpoint: String) -> URL? {
        URL(string: "\(effectiveURL.absoluteString)\(endpoint)")
    }

    /// Only pages served by the configured miner may change native settings.
    func isMinerOrigin(_ url: URL?) -> Bool {
        guard let url else { return false }
        let miner = effectiveURL
        return url.scheme == miner.scheme && url.host == miner.host && url.port == miner.port
    }

    /// Short connection label used in the window title.
    /// Pass `localFallback: true` when remote settings are kept but the app temporarily uses the local daemon.
    var windowModeText: String {
        windowModeText(localFallback: false)
    }

    func windowModeText(localFallback: Bool) -> String {
        if localFallback {
            return "Local [fallback]"
        }
        guard isRemote else { return "Local" }
        let route = (usingDirect && directBaseURL != nil) ? "Direct" : "Remote"
        return "\(route) [\(effectiveURL.host ?? "VPS")]"
    }

    /// Probe URL for the saved remote server (or its direct route), used while on local fallback.
    var remoteRecoveryProbeURL: URL? {
        let remote: ConnectionSettings
        if isRemote {
            remote = self
        } else if let switched = switching(toRemote: true) {
            remote = switched
        } else {
            return nil
        }
        return remote.directProbeURL
            ?? URL(string: "\(remote.serverBaseURL.absoluteString)/api/status")
    }

    /// Applies a `connection` request from the dashboard's Settings page.
    /// Local always targets the local daemon and keeps the saved remote URL. Remote needs an http(s) URL with a host.
    /// An absent `apiKey` keeps the saved key; a string (even empty) replaces it.
    /// An absent `directURL` keeps the saved one; an empty string removes it.
    func applying(_ request: [String: Any]) -> Result<ConnectionSettings, ConnectionSettingsError> {
        guard let mode = request["mode"] as? String, mode == "local" || mode == "remote" else {
            return .failure(.invalidMode)
        }
        let remote = mode == "remote"
        var newURL = serverURL
        var newDirect = directURL
        if remote {
            let raw = (request["serverURL"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard Self.validHTTPURL(raw) != nil else {
                return .failure(.invalidServerURL)
            }
            newURL = raw
            if let direct = request["directURL"] as? String {
                let trimmed = direct.trimmingCharacters(in: .whitespacesAndNewlines)
                guard trimmed.isEmpty || Self.validHTTPURL(trimmed) != nil else {
                    return .failure(.invalidDirectURL)
                }
                newDirect = ConnectionSettings(isRemote: true, serverURL: nil, apiKey: nil, directURL: trimmed).directURL
            }
        }
        var updated = self
        updated.isRemote = remote
        updated.serverURL = newURL
        updated.directURL = newDirect
        updated.usingDirect = false // re-checked after every change
        if let key = request["apiKey"] as? String {
            updated.apiKey = key.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return .success(updated)
    }

    /// Values saved by the native "Connection Settings…" dialog (fields are submitted as shown).
    /// An invalid direct URL is dropped rather than saved.
    static func fromConnectionDialog(remote: Bool, serverURL: String, apiKey: String, directURL: String = "") -> ConnectionSettings {
        let url = serverURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let direct = validHTTPURL(directURL) != nil ? directURL : ""
        // Local always means this Mac's daemon; the URL field is kept for switching back to remote.
        return ConnectionSettings(
            isRemote: remote,
            serverURL: url.isEmpty ? (remote ? "http://vps:23432" : localServerURL) : url,
            apiKey: apiKey.trimmingCharacters(in: .whitespacesAndNewlines),
            directURL: direct
        )
    }
}

enum ConnectionSettingsError: Error, Equatable {
    case invalidMode
    case invalidServerURL
    case invalidDirectURL

    /// Shown on the dashboard's Settings page.
    var message: String {
        switch self {
        case .invalidMode: return "Choose a local or remote miner."
        case .invalidServerURL: return "Enter a server URL starting with http:// or https://."
        case .invalidDirectURL: return "Enter a direct URL starting with http:// or https://, or leave it empty."
        }
    }
}
