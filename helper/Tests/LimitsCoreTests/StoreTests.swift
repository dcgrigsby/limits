import Foundation
@testable import LimitsCore
import Testing

// SnapshotStore, SettingsStore and AtomicFile, each against its own
// temporary root directory.

private func temporaryRoot() throws -> URL {
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("limits-store-tests-\(UUID().uuidString)", isDirectory: true)
        .appendingPathComponent("Limits", isDirectory: true)
    return url
}

private func posixMode(_ url: URL) throws -> Int {
    let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
    return (attributes[.posixPermissions] as? NSNumber)?.intValue ?? -1
}

private func entries(_ directory: URL) throws -> [String] {
    try FileManager.default.contentsOfDirectory(atPath: directory.path).sorted()
}

private let sampleUsage = NormalizedUsage(
    windows: [
        UsageWindow(id: "codex:10080", label: "7d", minutes: 10080, scope: nil,
                    usedPercent: 76, remainingPercent: 24, resetsAt: iso("2026-12-10T07:38:22Z")),
    ],
    plan: "plus"
)

@Suite("Store: atomic files")
struct AtomicFileStoreTests {
    @Test("a new file and its directory are created with modes 0600 and 0700")
    func createsWithMode() throws {
        let root = try temporaryRoot()
        let url = root.appendingPathComponent("x.json")
        try AtomicFile.write(Data("{}".utf8), to: url)
        #expect(try posixMode(url) == 0o600)
        #expect(try posixMode(root) == 0o700)
        #expect(try Data(contentsOf: url) == Data("{}".utf8))
    }

    @Test("rewriting replaces the file, fixes a looser mode, and leaves no temp file")
    func replacesAtomically() throws {
        let root = try temporaryRoot()
        let url = root.appendingPathComponent("x.json")
        try AtomicFile.write(Data("old".utf8), to: url)
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: url.path)
        let before = try FileManager.default.attributesOfItem(atPath: url.path)[.systemFileNumber] as? Int

        try AtomicFile.write(Data("new".utf8), to: url)

        let after = try FileManager.default.attributesOfItem(atPath: url.path)[.systemFileNumber] as? Int
        #expect(try Data(contentsOf: url) == Data("new".utf8))
        #expect(try posixMode(url) == 0o600)
        // A rename puts a different inode at the path; an in-place write would not.
        #expect(before != after)
        #expect(try entries(root) == ["x.json"])
    }

    @Test("a failed write leaves the old file and no temp file")
    func failedWriteKeepsOldFile() throws {
        let root = try temporaryRoot()
        let url = root.appendingPathComponent("x.json")
        try AtomicFile.write(Data("old".utf8), to: url)
        // Renaming a file over a non-empty directory fails.
        let blocker = root.appendingPathComponent("dir")
        try AtomicFile.write(Data("y".utf8), to: blocker.appendingPathComponent("inner"))
        #expect(throws: AtomicFileError.self) { try AtomicFile.write(Data("new".utf8), to: blocker) }
        #expect(try Data(contentsOf: url) == Data("old".utf8))
        #expect(try entries(root) == ["dir", "x.json"])
    }

    @Test("reading a missing file gives nil")
    func readMissing() throws {
        #expect(try AtomicFile.readIfPresent(try temporaryRoot().appendingPathComponent("none.json")) == nil)
    }
}

@Suite("Store: snapshot merge rule")
struct SnapshotMergeStoreTests {
    @Test("a success replaces windows, plan and fetchedAt, and clears the error")
    func successReplaces() {
        let previous = ProviderSnapshot(
            windows: freshSnapshot().windows, plan: "pro", fetchedAt: quotaNow.addingTimeInterval(-600),
            error: "network", errorAt: quotaNow.addingTimeInterval(-60), source: "codex-app-server"
        )
        let next = previous.merging(success: sampleUsage, fetchedAt: quotaNow, source: "codex-app-server")
        #expect(next.windows == sampleUsage.windows)
        #expect(next.plan == "plus")
        #expect(next.fetchedAt == quotaNow)
        #expect(next.error == nil)
        #expect(next.errorAt == nil)
        #expect(next.source == "codex-app-server")
    }

    @Test("a success with no plan clears the old plan")
    func successReplacesPlan() {
        let previous = ProviderSnapshot(plan: "pro")
        let next = previous.merging(success: NormalizedUsage(windows: []), fetchedAt: quotaNow, source: nil)
        #expect(next.plan == nil)
        #expect(next.windows.isEmpty)
    }

    @Test("a failure keeps the last windows, plan and fetchedAt, and sets error and errorAt")
    func failureKeeps() {
        let previous = ProviderSnapshot(
            windows: sampleUsage.windows, plan: "plus", fetchedAt: quotaNow.addingTimeInterval(-600),
            source: "codex-app-server"
        )
        let next = previous.merging(failure: "rate_limited", at: quotaNow)
        #expect(next.windows == previous.windows)
        #expect(next.plan == "plus")
        #expect(next.fetchedAt == previous.fetchedAt)
        #expect(next.source == "codex-app-server")
        #expect(next.error == "rate_limited")
        #expect(next.errorAt == quotaNow)
    }
}

@Suite("Store: SnapshotStore")
struct SnapshotStoreTests {
    @Test("a missing file loads as empty")
    func missingIsEmpty() throws {
        let store = SnapshotStore(root: try temporaryRoot())
        #expect(try store.load().isEmpty)
        #expect(try store.snapshot(for: "codex") == nil)
    }

    @Test("success then failure then success, persisted per provider with mode 0600")
    func recordsAndPersists() throws {
        let root = try temporaryRoot()
        let store = SnapshotStore(root: root)
        try store.recordSuccess(provider: "codex", usage: sampleUsage, fetchedAt: quotaNow, source: "codex-app-server")
        try store.recordFailure(provider: "claude", error: "no_data", at: quotaNow)
        let failed = try store.recordFailure(provider: "codex", error: "network", at: quotaNow.addingTimeInterval(300))

        #expect(failed.windows == sampleUsage.windows)
        #expect(failed.fetchedAt == quotaNow)
        #expect(failed.error == "network")

        // A fresh store reads the same state back from disk.
        let reloaded = try SnapshotStore(root: root).load()
        #expect(reloaded["codex"] == failed)
        #expect(reloaded["claude"] == ProviderSnapshot(error: "no_data", errorAt: quotaNow))
        #expect(try posixMode(store.fileURL) == 0o600)
        #expect(try entries(root) == ["snapshots.json"])

        let recovered = try store.recordSuccess(provider: "codex", usage: NormalizedUsage(windows: []), fetchedAt: quotaNow.addingTimeInterval(600))
        #expect(recovered.error == nil && recovered.errorAt == nil)
        #expect(recovered.source == "codex-app-server")
    }

    @Test("dates round-trip with milliseconds")
    func datesRoundTrip() throws {
        let store = SnapshotStore(root: try temporaryRoot())
        let when = Date(timeIntervalSince1970: 1_796_745_600.25)
        try store.recordSuccess(provider: "codex", usage: sampleUsage, fetchedAt: when)
        #expect(try store.snapshot(for: "codex")?.fetchedAt == when)
        #expect(try store.snapshot(for: "codex")?.windows.first?.resetsAt == iso("2026-12-10T07:38:22Z"))
    }

    @Test("a corrupt or foreign-version file loads as empty and is replaced on the next record")
    func corruptIsEmpty() throws {
        let root = try temporaryRoot()
        let store = SnapshotStore(root: root)
        try AtomicFile.write(Data("not json".utf8), to: store.fileURL)
        #expect(try store.load().isEmpty)
        try AtomicFile.write(Data(#"{"schemaVersion": 99, "providers": {}}"#.utf8), to: store.fileURL)
        #expect(try store.load().isEmpty)
        try store.recordFailure(provider: "codex", error: "network", at: quotaNow)
        #expect(try store.load().keys.sorted() == ["codex"])
    }

    @Test("concurrent records from one store all land")
    func concurrentRecords() async throws {
        let store = SnapshotStore(root: try temporaryRoot())
        await withTaskGroup(of: Void.self) { group in
            for index in 0..<20 {
                group.addTask {
                    _ = try? store.recordFailure(provider: "p\(index)", error: "e", at: quotaNow)
                }
            }
        }
        #expect(try store.load().count == 20)
    }
}

@Suite("Store: SettingsStore")
struct SettingsStoreTests {
    @Test("defaults: Claude then Codex enabled, both opt-ins off, no device")
    func defaults() throws {
        let load = try SettingsStore(root: try temporaryRoot()).load()
        #expect(load.outcome == .missing)
        #expect(load.outcome.needsSave)
        #expect(load.settings.schemaVersion == LimitsSettings.currentSchemaVersion)
        #expect(load.settings.enabledProviderIDs == ["claude", "codex"])
        #expect(load.settings.optIns == OptIns(claudeProbe: false, claudeOAuth: false))
        #expect(load.settings.pairedDevice == nil)
    }

    @Test("settings round-trip, with mode 0600")
    func roundTrip() throws {
        let root = try temporaryRoot()
        let store = SettingsStore(root: root)
        let settings = LimitsSettings(
            providers: [
                ProviderSetting(id: "codex", enabled: true, hiddenWindowIDs: ["codex:300"]),
                ProviderSetting(id: "claude", enabled: false),
            ],
            optIns: OptIns(claudeProbe: true, claudeOAuth: false),
            pairedDevice: PairedDevice(
                identifier: UUID(uuidString: "6F1C2B4E-1D2A-4E5F-9A0B-1C2D3E4F5A6B")!,
                name: "OD-4F2A",
                displayConfig: CachedDisplayConfig(
                    pixelWidth: 400, pixelHeight: 300, rotation: 90,
                    raw: Data([0x01, 0x02, 0xFE]), readAt: quotaNow
                )
            )
        )
        try store.save(settings)

        let load = try SettingsStore(root: root).load()
        #expect(load.outcome == .loaded)
        #expect(!load.outcome.needsSave)
        #expect(load.settings == settings)
        #expect(load.settings.enabledProviderIDs == ["codex"])
        #expect(try posixMode(store.fileURL) == 0o600)
        #expect(try entries(root) == ["settings.json"])
    }

    @Test("update loads, changes and saves")
    func update() throws {
        let store = SettingsStore(root: try temporaryRoot())
        try store.update { $0.optIns.claudeOAuth = true }
        try store.update { $0.providers.reverse() }
        let settings = try store.load().settings
        #expect(settings.optIns.claudeOAuth)
        #expect(!settings.optIns.claudeProbe)
        #expect(settings.providers.map(\.id) == ["codex", "claude"])
    }

    @Test("missing keys in a current-version file take their defaults")
    func missingKeysDefault() throws {
        let store = SettingsStore(root: try temporaryRoot())
        try AtomicFile.write(Data(#"{"schemaVersion": 1, "providers": [{"id": "codex"}]}"#.utf8), to: store.fileURL)
        let load = try store.load()
        #expect(load.outcome == .loaded)
        #expect(load.settings.providers == [ProviderSetting(id: "codex")])
        #expect(load.settings.optIns == OptIns())
    }

    @Test("an unversioned or older file with no migration path resets to defaults")
    func olderWithoutPathResets() throws {
        let store = SettingsStore(root: try temporaryRoot())
        try AtomicFile.write(Data(#"{"enabledProviders": ["codex"]}"#.utf8), to: store.fileURL)
        #expect(try store.load() == SettingsLoad(settings: .defaults, outcome: .reset(.unsupportedVersion(nil))))

        let v2 = SettingsStore(root: store.root, migrations: SettingsMigrations(currentVersion: 3, steps: [2: { $0 }]))
        try AtomicFile.write(Data(#"{"schemaVersion": 1}"#.utf8), to: store.fileURL)
        #expect(try v2.load().outcome == .reset(.unsupportedVersion(1)))
    }

    @Test("an older file migrates through the hook, one step per version")
    func olderMigrates() throws {
        let root = try temporaryRoot()
        // Pretend version 0 stored a list of enabled provider IDs and a probe flag.
        let migrations = SettingsMigrations(currentVersion: 1, steps: [
            0: { json in
                let ids = json["enabledProviders"]?.arrayValue?.compactMap(\.stringValue) ?? []
                let probe: JSONValue = json["probe"] ?? .bool(false)
                return .object([
                    "providers": .array(ids.map { .object(["id": .string($0)]) }),
                    "optIns": .object(["claudeProbe": probe]),
                ])
            },
        ])
        let store = SettingsStore(root: root, migrations: migrations)
        try AtomicFile.write(Data(#"{"schemaVersion": 0, "enabledProviders": ["codex", "claude"], "probe": true}"#.utf8), to: store.fileURL)

        let load = try store.load()
        #expect(load.outcome == .migrated(from: 0))
        #expect(load.outcome.needsSave)
        #expect(load.settings.schemaVersion == 1)
        #expect(load.settings.providers.map(\.id) == ["codex", "claude"])
        #expect(load.settings.optIns == OptIns(claudeProbe: true, claudeOAuth: false))

        // Loading never writes; saving stamps the current version.
        #expect(try JSONValue(data: Data(contentsOf: store.fileURL))["schemaVersion"]?.numberValue == 0)
        try store.save(load.settings)
        #expect(try store.load().outcome == .loaded)
    }

    @Test("a failing migration step resets to defaults")
    func failingStepResets() throws {
        struct Boom: Error {}
        let store = SettingsStore(root: try temporaryRoot(), migrations: SettingsMigrations(currentVersion: 1, steps: [0: { _ in throw Boom() }]))
        try AtomicFile.write(Data(#"{"schemaVersion": 0}"#.utf8), to: store.fileURL)
        #expect(try store.load() == SettingsLoad(settings: .defaults, outcome: .reset(.migrationFailed(from: 0))))
    }

    @Test("a newer, corrupt or invalid file resets to defaults without throwing")
    func unusableResets() throws {
        let store = SettingsStore(root: try temporaryRoot())
        try AtomicFile.write(Data(#"{"schemaVersion": 7}"#.utf8), to: store.fileURL)
        #expect(try store.load().outcome == .reset(.newerVersion(7)))
        try AtomicFile.write(Data("{not json".utf8), to: store.fileURL)
        #expect(try store.load().outcome == .reset(.unreadable))
        try AtomicFile.write(Data("[1, 2]".utf8), to: store.fileURL)
        #expect(try store.load().outcome == .reset(.unreadable))
        try AtomicFile.write(Data(#"{"schemaVersion": 1, "providers": "codex"}"#.utf8), to: store.fileURL)
        #expect(try store.load() == SettingsLoad(settings: .defaults, outcome: .reset(.invalid)))
    }

    @Test("the shipped migrations end at the current schema version")
    func standardMigrations() {
        #expect(SettingsMigrations.standard.currentVersion == LimitsSettings.currentSchemaVersion)
    }
}
