import Foundation
@testable import LimitsCore
import Testing

// Onboarding and uninstall support: provider detection, the uninstaller,
// the cached display config, the onboarding flag and adopting the pairing
// push. `swift test --filter Setup` runs them.

private func temporaryRoot(_ name: String) -> URL {
    FileManager.default.temporaryDirectory
        .appendingPathComponent("limits-setup-\(name)-\(UUID().uuidString)", isDirectory: true)
}

private func makeExecutable(at url: URL) throws {
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data("#!/bin/sh\n".utf8).write(to: url)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
}

@Suite("Setup: provider detection")
struct SetupProviderDetectionTests {
    private func snapshot() -> ProviderSnapshot {
        ProviderSnapshot(fetchedAt: Date(), source: "test")
    }

    @Test("Codex results map to onboarding states")
    func codexStates() {
        #expect(CodexSetupState.classify(.success(snapshot())) == .signedIn)
        #expect(CodexSetupState.classify(.failure(CodexAppServerError(.codexNotFound))) == .notFound)
        #expect(CodexSetupState.classify(.failure(CodexAppServerError(.rpcError))) == .notSignedIn)
        #expect(CodexSetupState.classify(.failure(CodexAppServerError(.noWindows))) == .notSignedIn)
        guard case .unavailable = CodexSetupState.classify(.failure(CodexAppServerError(.timeout))) else {
            Issue.record("a timeout should be unavailable")
            return
        }
        guard case .unavailable = CodexSetupState.classify(.failure(CodexAppServerError(.spawnFailed))) else {
            Issue.record("a spawn failure should be unavailable")
            return
        }
    }

    @Test("Claude Code is found by ~/.claude, by PATH, or by a fallback under home; otherwise not")
    func claudeCode() throws {
        let root = temporaryRoot("claude")
        defer { try? FileManager.default.removeItem(at: root) }
        let home = root.appendingPathComponent("home", isDirectory: true)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)

        let none = ClaudeCodeDetector(homeDirectory: home, searchPath: "", fallbackPaths: ["~/.local/bin/claude"])
        #expect(!none.isPresent)
        #expect(none.locateExecutable() == nil)

        let bin = root.appendingPathComponent("bin", isDirectory: true)
        try makeExecutable(at: bin.appendingPathComponent("claude"))
        let onPath = ClaudeCodeDetector(homeDirectory: home, searchPath: "/nonexistent:\(bin.path)", fallbackPaths: [])
        #expect(onPath.isPresent)
        #expect(onPath.locateExecutable()?.path == bin.appendingPathComponent("claude").path)

        try makeExecutable(at: home.appendingPathComponent(".local/bin/claude"))
        let fallback = ClaudeCodeDetector(homeDirectory: home, searchPath: "", fallbackPaths: ["~/.local/bin/claude"])
        #expect(fallback.locateExecutable()?.path == home.appendingPathComponent(".local/bin/claude").path)

        let configOnly = root.appendingPathComponent("home2", isDirectory: true)
        try FileManager.default.createDirectory(
            at: configOnly.appendingPathComponent(".claude"), withIntermediateDirectories: true)
        #expect(ClaudeCodeDetector(homeDirectory: configOnly, searchPath: "", fallbackPaths: []).isPresent)
    }
}

@Suite("Setup: uninstaller")
struct SetupUninstallerTests {
    private let tee = URL(fileURLWithPath: "/Applications/Limits.app/Contents/Helpers/limits-statusline")

    private struct Sandbox {
        let root = temporaryRoot("uninstall")
        var home: URL { root.appendingPathComponent("home", isDirectory: true) }
        var support: URL { root.appendingPathComponent("Support/Limits", isDirectory: true) }
        var logs: URL { root.appendingPathComponent("Logs/Limits", isDirectory: true) }
        var settings: URL { home.appendingPathComponent(".claude/settings.json") }
        var files: ClaudeStatusLineFiles { ClaudeStatusLineFiles(directory: support) }

        func write(_ text: String, to url: URL) throws {
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: url)
        }

        func exists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path) }
    }

    private func installer(_ box: Sandbox) -> ClaudeSettingsInstaller {
        ClaudeSettingsInstaller(statusLineExecutable: tee, homeDirectory: box.home, files: box.files)
    }

    private func uninstaller(_ box: Sandbox) -> LimitsUninstaller {
        LimitsUninstaller(statusLine: installer(box), supportDirectory: box.support, logsDirectory: box.logs)
    }

    @Test("restores the original status line byte for byte, then deletes support and logs")
    func restoresAndDeletes() throws {
        let box = Sandbox()
        defer { try? FileManager.default.removeItem(at: box.root) }
        let original = """
            {
              "model": "opus",
              "statusLine": { "type": "command", "command": "~/bin/my-line.sh" }
            }

            """
        try box.write(original, to: box.settings)
        try box.write("{}", to: box.support.appendingPathComponent("settings.json"))
        try box.write("log", to: box.logs.appendingPathComponent("limits.log"))
        #expect(try installer(box).install() == .installed(preservedOriginal: true))

        let report = uninstaller(box).run()
        #expect(report.statusLine == .restored)
        #expect(String(decoding: try Data(contentsOf: box.settings), as: UTF8.self) == original)
        #expect(!box.exists(box.support))
        #expect(!box.exists(box.logs))
        #expect(report.removed.map(\.path) == [box.support.path, box.logs.path])
        #expect(report.lines.first == "Restored your Claude Code status line.")
    }

    @Test("removes a status line Limits added to a file that had none")
    func removesAdded() throws {
        let box = Sandbox()
        defer { try? FileManager.default.removeItem(at: box.root) }
        let original = "{\n  \"model\": \"opus\"\n}\n"
        try box.write(original, to: box.settings)
        _ = try installer(box).install()
        #expect(uninstaller(box).run().statusLine == .removed)
        #expect(String(decoding: try Data(contentsOf: box.settings), as: UTF8.self) == original)
    }

    @Test("leaves a status line someone else changed, and still deletes the folders")
    func leavesOthers() throws {
        let box = Sandbox()
        defer { try? FileManager.default.removeItem(at: box.root) }
        try box.write("{}\n", to: box.settings)
        _ = try installer(box).install()
        let theirs = "{\"statusLine\": {\"type\": \"command\", \"command\": \"other\"}}\n"
        try box.write(theirs, to: box.settings)

        let report = uninstaller(box).run()
        #expect(report.statusLine == .leftAlone)
        #expect(String(decoding: try Data(contentsOf: box.settings), as: UTF8.self) == theirs)
        #expect(!box.exists(box.support))
    }

    @Test("keeps the support folder, with the saved original, when settings.json cannot be read")
    func keepsSupportOnFailure() throws {
        let box = Sandbox()
        defer { try? FileManager.default.removeItem(at: box.root) }
        try box.write("{\"statusLine\": {\"type\": \"command\", \"command\": \"mine\"}}\n", to: box.settings)
        _ = try installer(box).install()
        try box.write("{ not json", to: box.settings)
        try box.write("log", to: box.logs.appendingPathComponent("limits.log"))

        let report = uninstaller(box).run()
        guard case .failed = report.statusLine else {
            Issue.record("expected a failure, got \(report.statusLine)")
            return
        }
        #expect(box.exists(box.files.original))
        #expect(!box.exists(box.logs))
        #expect(report.kept.count == 1)
    }

    @Test("with nothing installed and no folders, reports nothing to do")
    func nothingInstalled() {
        let box = Sandbox()
        let report = uninstaller(box).run()
        #expect(report.statusLine == .notInstalled)
        #expect(report.removed.isEmpty)
        #expect(report.lines.isEmpty)
    }
}

@Suite("Setup: settings and pairing")
struct SetupPairingTests {
    @Test("onboardingCompleted defaults to false, is read when missing, and round-trips")
    func onboardingFlag() throws {
        #expect(LimitsSettings.defaults.onboardingCompleted == false)
        let old = try JSONDecoder().decode(LimitsSettings.self, from: Data(#"{"schemaVersion": 1}"#.utf8))
        #expect(old.onboardingCompleted == false)

        let root = temporaryRoot("settings")
        defer { try? FileManager.default.removeItem(at: root) }
        let store = SettingsStore(root: root)
        try store.update { $0.onboardingCompleted = true }
        #expect(try store.load().settings.onboardingCompleted == true)
    }

    @Test("a config read caches as size, rotation and raw bytes, and parses back")
    func cachedConfig() throws {
        let config = try ODConfig(notifications: try ODUploaderTests.configNotifications())
        let readAt = Date(timeIntervalSince1970: 1_796_900_000)
        let cached = CachedDisplayConfig(config, readAt: readAt)
        #expect(cached.pixelWidth == Int(config.display.pixelWidth))
        #expect(cached.pixelHeight == Int(config.display.pixelHeight))
        #expect(cached.rotation == config.display.rotation.degrees)
        #expect(cached.readAt == readAt)
        #expect(cached.parsedConfig == config)

        let encoded = try StoreJSON.encoder().encode(PairedDevice(identifier: UUID(), name: "OD1234", displayConfig: cached))
        let decoded = try StoreJSON.decoder().decode(PairedDevice.self, from: encoded)
        #expect(decoded.displayConfig?.parsedConfig == config)
    }

    @Test("an adopted pairing push is not pushed again by the next collection or offer")
    func adoptPush() async throws {
        let world = PushCoordinatorTests.World()
        let (coordinator, stub) = try await PushCoordinatorTests.make(world)
        let frame = PushCoordinatorTests.frame("paired", at: world.now)
        await coordinator.adoptPush(frame, at: world.now)
        #expect(await coordinator.lastOutcome == .pushed(.contentChanged))

        world.advance(10)
        await coordinator.collectionFinished(success: true)
        #expect(await coordinator.offer(PushCoordinatorTests.frame("paired", at: world.now)) == .skipped(.unchanged))
        #expect(await stub.pushCount == 0)

        // A real change still waits out the minimum interval, then goes out.
        world.advance(300)
        #expect(await coordinator.offer(PushCoordinatorTests.frame("changed", at: world.now)) == .pushed(.contentChanged))
        #expect(await stub.pushCount == 1)
    }
}
