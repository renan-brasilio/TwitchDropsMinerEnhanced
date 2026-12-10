import Foundation

/// The command that starts a local miner checkout (`main.py`) when none is answering on loopback.
struct BackendLaunch: Equatable {
    let executable: String
    let arguments: [String]
    let workingDirectory: String
}

enum LocalBackend {
    /// Development checkouts used when the app is installed outside them (for example from a `.dmg`).
    static let knownCheckouts = [
        "/Users/renanrocha/tmp/TwitchDropsMinerEnhanced",
        "/Users/renanrocha/Projects/TwitchDropsMinerEnhanced",
    ]

    /// Kept for older call sites and tests; the first known checkout.
    static var developerCheckout: String { knownCheckouts[0] }

    /// Directories searched for `main.py`, in order. The process working directory is not one of
    /// them: it is unrelated to where the app or its checkout lives.
    static func searchRoots(bundleURL: URL) -> [String] {
        let container = bundleURL.deletingLastPathComponent().path
        return [
            container,
            (container as NSString).appendingPathComponent(".."),
        ] + knownCheckouts
    }

    /// The first `main.py` found, run by the venv next to it, else a known checkout's venv, else system Python.
    static func launch(bundleURL: URL,
                       fileExists: (String) -> Bool = { FileManager.default.fileExists(atPath: $0) }) -> BackendLaunch? {
        guard let scriptDir = searchRoots(bundleURL: bundleURL)
            .first(where: { fileExists(($0 as NSString).appendingPathComponent("main.py")) }) else { return nil }
        let script = (scriptDir as NSString).appendingPathComponent("main.py")
        var pythonCandidates = [(scriptDir as NSString).appendingPathComponent("venv/bin/python")]
        pythonCandidates.append(contentsOf: knownCheckouts.map {
            ($0 as NSString).appendingPathComponent("venv/bin/python")
        })
        let python = pythonCandidates.first(where: fileExists) ?? "/usr/bin/python3"
        // Run the interpreter directly: paths are arguments, never shell source.
        return BackendLaunch(executable: python, arguments: [script, "--no-browser"], workingDirectory: scriptDir)
    }
}
