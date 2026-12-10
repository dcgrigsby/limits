import Foundation
@testable import LimitsCore
import Testing

// The Collector (backoff, merge rules, restart), the plain-language provider
// states for the menu, and the status-line cache watch.

private func collectorRoot() -> URL {
    FileManager.default.temporaryDirectory
        .appendingPathComponent("limits-collector-tests-\(UUID().uuidString)", isDirectory: true)
}

private let base = Date(timeIntervalSince1970: 1_796_900_000)

private func window(_ remaining: Double, resetsIn: TimeInterval = 3600) -> UsageWindow {
    UsageWindow(id: "x:300", label: "5h", minutes: 300, scope: nil,
                usedPercent: 100 - remaining, remainingPercent: remaining,
                resetsAt: base.addingTimeInterval(resetsIn))
}

/// A settable clock shared with the collector.
private final class TestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Date
    init(_ start: Date) { value = start }
    var now: Date { lock.withLock { value } }
    func advance(_ seconds: TimeInterval) { lock.withLock { value = value.addingTimeInterval(seconds) } }
}

/// A provider that returns scripted results and counts its calls.
private final class FakeProvider: UsageProvider, @unchecked Sendable {
    let id: String
    let obeysBackoff: Bool
    private let lock = NSLock()
    private var script: [ProviderFetchResult]
    private(set) var calls = 0
    private let gate: AsyncStream<Void>?
    private let returned: AsyncStream<Void>.Continuation?

    /// `returned`, if given, gets one element each time `fetch` is about to return.
    init(
        id: String, obeysBackoff: Bool = true, script: [ProviderFetchResult],
        gate: AsyncStream<Void>? = nil, returned: AsyncStream<Void>.Continuation? = nil
    ) {
        self.id = id
        self.obeysBackoff = obeysBackoff
        self.script = script
        self.gate = gate
        self.returned = returned
    }

    var callCount: Int { lock.withLock { calls } }

    func fetch() async -> ProviderFetchResult {
        let result: ProviderFetchResult = lock.withLock {
            calls += 1
            return script.count > 1 ? script.removeFirst() : script[0]
        }
        if let gate { for await _ in gate { break } }
        returned?.yield()
        return result
    }
}

private func success(_ remaining: Double, fetchedAt: Date? = nil) -> ProviderFetchResult {
    .success(ProviderSnapshot(windows: [window(remaining)], plan: "plus", fetchedAt: fetchedAt, source: "fake"))
}

@Suite("Collector")
struct CollectorTests {
    @Test("a success stores the windows; a later failure keeps them and records the error")
    func mergeRules() async throws {
        let clock = TestClock(base)
        let store = SnapshotStore(root: collectorRoot())
        let collector = Collector(store: store, now: { clock.now })
        let provider = FakeProvider(id: "codex", script: [success(80), .failure(code: "timeout", detail: nil)])

        let first = await collector.collect([provider], trigger: .launch)
        #expect(first.outcomes["codex"] == .collected)
        #expect(first.anySuccess)
        #expect(first.snapshots["codex"]?.windows.map(\.remainingPercent) == [80])
        #expect(first.snapshots["codex"]?.fetchedAt == base)

        clock.advance(Backoff.minimumInterval)
        let second = await collector.collect([provider], trigger: .timer)
        #expect(second.outcomes["codex"] == .failed(code: "timeout", detail: nil))
        let stored = try #require(try store.snapshot(for: "codex"))
        #expect(stored.windows.map(\.remainingPercent) == [80])
        #expect(stored.error == "timeout")
        #expect(stored.errorAt == clock.now)
    }

    @Test("a provider that obeys backoff is not asked again within 5 minutes, less the slack")
    func minimumInterval() async {
        let clock = TestClock(base)
        let collector = Collector(store: SnapshotStore(root: collectorRoot()), now: { clock.now })
        let provider = FakeProvider(id: "codex", script: [success(80)])

        _ = await collector.collect([provider], trigger: .launch)
        clock.advance(60)
        let early = await collector.collect([provider], trigger: .manual)
        #expect(early.outcomes["codex"] == .waiting(until: base.addingTimeInterval(Backoff.minimumInterval - Backoff.slack)))
        #expect(!early.calledAny)
        #expect(provider.callCount == 1)

        clock.advance(Backoff.minimumInterval - Backoff.slack - 60)
        let due = await collector.collect([provider], trigger: .timer)
        #expect(due.outcomes["codex"] == .collected)
        #expect(provider.callCount == 2)
    }

    @Test("the local status-line provider is read every time")
    func localProviderIgnoresBackoff() async {
        let clock = TestClock(base)
        let collector = Collector(store: SnapshotStore(root: collectorRoot()), now: { clock.now })
        let claude = FakeProvider(id: "claude", obeysBackoff: false, script: [success(50)])
        for _ in 0..<3 {
            _ = await collector.collect([claude], trigger: .statusLine)
            clock.advance(5)
        }
        #expect(claude.callCount == 3)
    }

    @Test("a 429 waits 5 minutes, then doubles, honouring Retry-After, and the wait survives a restart")
    func rateLimitBackoff() async throws {
        let clock = TestClock(base)
        let root = collectorRoot()
        let store = SnapshotStore(root: root)
        let collector = Collector(store: store, now: { clock.now })
        let provider = FakeProvider(id: "codex", script: [
            .rateLimited(retryAfter: nil), .rateLimited(retryAfter: nil), .rateLimited(retryAfter: 7200), success(70),
        ])

        let first = await collector.collect([provider], trigger: .launch)
        #expect(first.outcomes["codex"] == .rateLimited(until: base.addingTimeInterval(300)))
        #expect(try store.snapshot(for: "codex")?.error == Collector.rateLimitedCode)

        clock.advance(300)
        let second = await collector.collect([provider], trigger: .timer)
        #expect(second.outcomes["codex"] == .rateLimited(until: clock.now.addingTimeInterval(600)))

        // Inside the 10-minute wait nothing goes out, even after a restart.
        clock.advance(400)
        let restarted = Collector(store: SnapshotStore(root: root), now: { clock.now })
        let waiting = await restarted.collect([provider], trigger: .launch)
        #expect(waiting.outcomes["codex"] == .waiting(until: clock.now.addingTimeInterval(200)))
        #expect(provider.callCount == 2)

        clock.advance(200)
        let third = await restarted.collect([provider], trigger: .timer)
        // Doubling would give 20 minutes; Retry-After asks for 2 hours, capped at 60 minutes.
        #expect(third.outcomes["codex"] == .rateLimited(until: clock.now.addingTimeInterval(3600)))

        clock.advance(3600)
        let recovered = await restarted.collect([provider], trigger: .timer)
        #expect(recovered.outcomes["codex"] == .collected)
        let stored = try #require(try store.snapshot(for: "codex"))
        #expect(stored.error == nil)
        #expect(stored.backoff?.backoffUntil == nil)
        #expect(stored.backoff?.lastAttemptAt == clock.now)
    }

    @Test("providers run concurrently, and one still running is not called again")
    func concurrentAndInFlight() async throws {
        let clock = TestClock(base)
        let store = SnapshotStore(root: collectorRoot())
        let collector = Collector(store: store, now: { clock.now })
        let (gate, release) = AsyncStream<Void>.makeStream()
        let (fastReturns, fastReturned) = AsyncStream<Void>.makeStream()
        let slow = FakeProvider(id: "codex", obeysBackoff: false, script: [success(10)], gate: gate)
        let fast = FakeProvider(id: "claude", obeysBackoff: false, script: [success(90)], returned: fastReturned)

        let running = Task { await collector.collect([slow, fast], trigger: .timer) }

        // Wait for the fast provider's first call to return, then for the
        // collector to record it: the result is stored in the same actor step
        // that takes "claude" out of the in-flight set. The slow one stays gated.
        var fastReturnIterator = fastReturns.makeAsyncIterator()
        _ = await fastReturnIterator.next()
        while try store.snapshot(for: "claude") == nil { await Task.yield() }
        while slow.callCount == 0 { await Task.yield() }
        #expect(slow.callCount == 1)
        #expect(fast.callCount == 1)

        // Both were called before the slow one returned.
        let overlap = await collector.collect([slow, fast], trigger: .statusLine)
        #expect(overlap.outcomes["codex"] == .inFlight)
        #expect(overlap.outcomes["claude"] == .collected)
        #expect(slow.callCount == 1)
        #expect(fast.callCount == 2)

        release.yield()
        release.finish()
        let report = await running.value
        #expect(report.outcomes["codex"] == .collected)
        #expect(report.outcomes["claude"] == .collected)
    }

    @Test("the enabled providers follow the settings order and skip ones with no collector")
    func enabledProviders() {
        let settings = LimitsSettings(providers: [
            ProviderSetting(id: "codex"),
            ProviderSetting(id: "future"),
            ProviderSetting(id: "claude"),
            ProviderSetting(id: "off", enabled: false),
        ])
        let ids = UsageProviders.enabled(in: settings, files: ClaudeStatusLineFiles(directory: collectorRoot())).map(\.id)
        #expect(ids == ["codex", "claude"])
        #expect(UsageProviders.displayName("codex") == "Codex")
    }
}

@Suite("Provider status text")
struct ProviderStatusTests {
    private let clock = ClockFormat(locale: Locale(identifier: "en_US_POSIX"), timeZone: TimeZone(identifier: "UTC")!)

    private func describe(
        _ id: String, _ snapshot: ProviderSnapshot?, outcome: ProviderCollectionOutcome? = nil,
        installed: Bool? = true, now: Date = base
    ) -> ProviderStatus {
        ProviderStatus.describe(
            id: id, name: UsageProviders.displayName(id), snapshot: snapshot, outcome: outcome,
            statusLineInstalled: installed, now: now, clock: clock)
    }

    @Test("fresh data shows its windows and no message")
    func fresh() {
        let status = describe("codex", ProviderSnapshot(windows: [window(80)], fetchedAt: base))
        #expect(status.usage == "5h 80% 1h")
        #expect(status.message == nil)
        #expect(status.headline == "Codex  5h 80% 1h")
        #expect(status.color == .green)
    }

    @Test("the plan's plain-language states")
    func plainLanguage() {
        #expect(describe("codex", ProviderSnapshot(error: "codex_not_found", errorAt: base)).headline
            == "Codex: Codex CLI not found")
        #expect(describe("codex", ProviderSnapshot(error: "rpc_error", errorAt: base)).message == "Codex not signed in")
        #expect(describe("claude", ProviderSnapshot(error: "no_statusline_yet", errorAt: base), installed: false).message
            == "Claude status line not installed")
        #expect(describe("claude", ProviderSnapshot(error: "no_statusline_yet", errorAt: base), installed: true).message
            == "No Claude data yet: use Claude Code once")
        #expect(describe("claude", nil).message == "Not collected yet")
        let limited = describe("codex", ProviderSnapshot(error: Collector.rateLimitedCode, errorAt: base),
                               outcome: .rateLimited(until: base.addingTimeInterval(300)))
        #expect(limited.message == "Rate-limited: retrying at \(clock.time(base.addingTimeInterval(300)))")
    }

    @Test("a stored 429 wait is reported after a restart, with no outcome yet")
    func storedRateLimit() {
        let until = base.addingTimeInterval(600)
        let snapshot = ProviderSnapshot(error: Collector.rateLimitedCode, errorAt: base,
                                        backoff: BackoffState(lastAttemptAt: base, backoffUntil: until, lastDelay: 600))
        #expect(describe("codex", snapshot).message == "Rate-limited: retrying at \(clock.time(until))")
        // Once the wait has passed it is just the error.
        #expect(describe("codex", snapshot, now: until.addingTimeInterval(1)).message == "Rate-limited")
    }

    @Test("an error older than the data is not shown; stale data says how old it is")
    func errorOrder() {
        let recovered = ProviderSnapshot(windows: [window(80)], fetchedAt: base,
                                         error: "timeout", errorAt: base.addingTimeInterval(-60))
        #expect(describe("codex", recovered).message == nil)

        let failedSince = ProviderSnapshot(windows: [window(80)], fetchedAt: base.addingTimeInterval(-60),
                                           error: "timeout", errorAt: base)
        let status = describe("codex", failedSince)
        #expect(status.usage == "5h 80% 1h")
        #expect(status.note == "Codex did not answer in time")

        let old = ProviderSnapshot(windows: [window(80, resetsIn: 7200)], fetchedAt: base.addingTimeInterval(-3600))
        let stale = describe("claude", old)
        #expect(stale.message == "Last Claude Code reply at \(clock.time(base.addingTimeInterval(-3600)))")
        #expect(stale.color == .grey)
    }

    @Test("the status-line install check reads ~/.claude/settings.json")
    func installCheck() throws {
        let home = collectorRoot()
        #expect(ClaudeStatusLineInstallation.isInstalled(homeDirectory: home) == false)
        let claude = home.appendingPathComponent(".claude", isDirectory: true)
        try FileManager.default.createDirectory(at: claude, withIntermediateDirectories: true)
        let settings = claude.appendingPathComponent("settings.json")
        try Data(#"{"statusLine": {"type": "command", "command": "~/bin/other"}}"#.utf8).write(to: settings)
        #expect(ClaudeStatusLineInstallation.isInstalled(homeDirectory: home) == false)
        try Data(#"{"statusLine": {"type": "command", "command": "/Applications/Limits.app/Contents/Helpers/limits-statusline"}}"#.utf8)
            .write(to: settings)
        #expect(ClaudeStatusLineInstallation.isInstalled(homeDirectory: home) == true)
        try Data("not json".utf8).write(to: settings)
        #expect(ClaudeStatusLineInstallation.isInstalled(homeDirectory: home) == nil)
    }
}

@Suite("File change watcher")
struct FileChangeWatcherTests {
    @Test("an atomic replace of the watched file calls back; other files in the folder do not")
    func atomicReplace() async throws {
        let root = collectorRoot()
        let files = ClaudeStatusLineFiles(directory: root)
        let (events, continuation) = AsyncStream<Void>.makeStream()
        let watcher = FileChangeWatcher(fileURL: files.cache) { continuation.yield() }
        try watcher.start()
        defer { watcher.stop() }

        try AtomicFile.write(Data("{}".utf8), to: root.appendingPathComponent("snapshots.json"))
        try AtomicFile.write(Data(#"{"capturedAt": "2026-12-10T00:00:00Z"}"#.utf8), to: files.cache)

        let received = await withTaskGroup(of: Bool.self) { group in
            group.addTask {
                for await _ in events { return true }
                return false
            }
            group.addTask {
                try? await Task.sleep(for: .seconds(5))
                return false
            }
            let first = await group.next() ?? false
            group.cancelAll()
            continuation.finish()
            return first
        }
        #expect(received)
    }
}
