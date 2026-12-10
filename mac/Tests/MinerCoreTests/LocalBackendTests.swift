import Foundation
import Testing
@testable import MinerCore

private func exists(_ paths: String...) -> (String) -> Bool {
    let present = Set(paths)
    return { present.contains($0) }
}

@Suite("Local backend discovery")
struct LocalBackendTests {
    let bundle = URL(fileURLWithPath: "/Users/me/Miner/TwitchDropsMinerEnhanced.app")

    @Test("The checkout around the app runs with its own venv, without a shell")
    func checkoutNextToTheApp() throws {
        let launch = try #require(LocalBackend.launch(
            bundleURL: bundle, fileExists: exists("/Users/me/Miner/main.py", "/Users/me/Miner/venv/bin/python")))
        #expect(launch == BackendLaunch(executable: "/Users/me/Miner/venv/bin/python",
                                        arguments: ["/Users/me/Miner/main.py", "--no-browser"],
                                        workingDirectory: "/Users/me/Miner"))
    }

    @Test("Paths with quotes or shell syntax are passed as plain arguments")
    func pathsAreNotShellParsed() throws {
        let dir = "/Users/me/x\"$(touch pwned)\""
        let app = URL(fileURLWithPath: "\(dir)/TwitchDropsMinerEnhanced.app")
        let launch = try #require(LocalBackend.launch(bundleURL: app, fileExists: exists("\(dir)/main.py")))
        #expect(launch.executable == "/usr/bin/python3")
        #expect(launch.arguments == ["\(dir)/main.py", "--no-browser"])
    }

    @Test("A main.py in the directory the app was launched from is never run")
    func workingDirectoryIsNotSearched() {
        let cwd = FileManager.default.currentDirectoryPath
        let launch = LocalBackend.launch(
            bundleURL: URL(fileURLWithPath: "/Applications/TwitchDropsMinerEnhanced.app"),
            fileExists: exists((cwd as NSString).appendingPathComponent("main.py")))
        #expect(launch == nil)
    }

    @Test("An app installed elsewhere falls back to a known development checkout")
    func developmentCheckout() throws {
        let dev = LocalBackend.developerCheckout
        let launch = try #require(LocalBackend.launch(
            bundleURL: URL(fileURLWithPath: "/Applications/TwitchDropsMinerEnhanced.app"),
            fileExists: exists("\(dev)/main.py", "\(dev)/venv/bin/python")))
        #expect(launch.executable == "\(dev)/venv/bin/python")
        #expect(launch.arguments == ["\(dev)/main.py", "--no-browser"])
    }

    @Test("The Projects checkout is searched after the tmp checkout")
    func projectsCheckout() throws {
        let projects = LocalBackend.knownCheckouts[1]
        let launch = try #require(LocalBackend.launch(
            bundleURL: URL(fileURLWithPath: "/Applications/TwitchDropsMinerEnhanced.app"),
            fileExists: exists("\(projects)/main.py", "\(projects)/venv/bin/python")))
        #expect(launch.executable == "\(projects)/venv/bin/python")
        #expect(launch.workingDirectory == projects)
    }
}
