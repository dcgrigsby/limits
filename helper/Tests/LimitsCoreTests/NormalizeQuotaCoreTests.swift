import Foundation
@testable import LimitsCore
import Testing

// Ports of every case in touchbar-layers' test/quota-core.test.mjs (commit
// 39b9b2f), in the same order. Each test's name ends with the reference
// case it ports (QC-01 ... QC-19). Suite names start with "Normalize" so
// `swift test --filter Normalize` runs them all.

/// 2026-12-08T16:00:00Z, the reference tests' NOW.
let quotaNow = Date(timeIntervalSince1970: 1_796_745_600)

func iso(_ text: String) -> Date {
    Timestamps.fromISO8601(.string(text))!
}

@Suite("Normalize: quota-core window labels")
struct NormalizeLabelTests {
    @Test("window labels come from the length (QC-01)")
    func labels() {
        #expect(Windows.label(minutes: 300) == "5h")
        #expect(Windows.label(minutes: 10080) == "7d")
        #expect(Windows.label(minutes: 1440) == "1d")
        #expect(Windows.label(minutes: 120) == "2h")
        #expect(Windows.label(minutes: nil) == "?")
    }
}

@Suite("Normalize: quota-core Codex")
struct NormalizeCodexTests {
    @Test("the real app-server sample gives one weekly window (QC-02)")
    func realSample() throws {
        let usage = try CodexNormalizer.normalize(data: Data(contentsOf: fixtureURL("codex-app-server.sanitized.json")))
        #expect(usage.windows.count == 1)
        #expect(usage.windows.first?.label == "7d")
        #expect(usage.windows.first?.remainingPercent == 24)
        #expect(usage.plan == "plus")
        let resetsAt = try #require(usage.windows.first?.resetsAt)
        #expect(Timestamps.iso8601(resetsAt).range(of: #"^\d{4}-\d\d-\d\dT"#, options: .regularExpression) != nil)
    }

    @Test("windows are told apart by length, not by slot (QC-03)")
    func byLengthNotSlot() {
        let usage = CodexNormalizer.normalize([
            "rateLimits": [
                "limitId": "codex",
                "primary": ["usedPercent": 90, "windowDurationMins": 10080, "resetsAt": 1],
                "secondary": ["usedPercent": 10, "windowDurationMins": 300, "resetsAt": 2],
            ],
        ])
        #expect(usage.windows.map(\.label) == ["5h", "7d"])
        #expect(usage.windows.first?.remainingPercent == 90)
    }

    @Test("several buckets, and rateLimitsByLimitId wins over rateLimits (QC-04)")
    func severalBuckets() {
        let usage = CodexNormalizer.normalize([
            "rateLimits": ["limitId": "codex", "primary": ["usedPercent": 1, "windowDurationMins": 300]],
            "rateLimitsByLimitId": [
                "codex": ["limitId": "codex", "primary": ["usedPercent": 20, "windowDurationMins": 300]],
                "spark": ["limitId": "spark", "limitName": "Spark", "primary": ["usedPercent": 50, "windowDurationMins": 10080]],
            ],
        ])
        #expect(usage.windows.map(\.label) == ["5h", "Spark 7d"])
        #expect(usage.windows.first?.usedPercent == 20)
        #expect(usage.windows.last?.scope == "Spark")
    }

    @Test("an empty or broken response gives no windows (QC-05)")
    func emptyOrBroken() {
        #expect(CodexNormalizer.normalize(nil).windows.isEmpty)
        #expect(CodexNormalizer.normalize(.null).windows.isEmpty)
        #expect(CodexNormalizer.normalize(["rateLimits": ["primary": nil, "secondary": nil]]).windows.isEmpty)
        #expect(CodexNormalizer.normalize(["rateLimits": ["primary": ["windowDurationMins": 300]]]).windows.isEmpty)
    }
}

@Suite("Normalize: quota-core Claude")
struct NormalizeClaudeTests {
    @Test("the keyed shape with a model limit (QC-06)")
    func keyedShape() {
        let usage = ClaudeNormalizer.normalize([
            "five_hour": ["utilization": 12.5, "resets_at": "2026-12-08T18:00:00+00:00"],
            "seven_day": ["utilization": 40, "resets_at": "2026-12-12T00:00:00Z"],
            "seven_day_opus": ["utilization": 70, "resets_at": "2026-12-12T00:00:00Z"],
            "seven_day_sonnet": nil,
            "extra_usage": ["is_enabled": false],
        ])
        #expect(usage.windows.map(\.label) == ["5h", "7d", "Opus 7d"])
        #expect(usage.windows.first?.remainingPercent == 87.5)
        #expect(usage.windows.first.flatMap(\.resetsAt).map(Timestamps.iso8601) == "2026-12-08T18:00:00.000Z")
    }

    @Test("a null utilization is skipped, not shown as 100% left (QC-07)")
    func nullUtilizationSkipped() {
        let usage = ClaudeNormalizer.normalize([
            "five_hour": ["utilization": nil, "resets_at": nil],
            "seven_day": ["utilization": 5, "resets_at": nil],
        ])
        #expect(usage.windows.map(\.label) == ["7d"])
    }

    @Test("the limits array shape (QC-08)")
    func limitsArray() {
        let usage = ClaudeNormalizer.normalize([
            "limits": [
                ["kind": "session", "utilization": 30, "resets_at": "2026-12-08T20:00:00Z"],
                ["kind": "weekly_scoped", "utilization": 55, "resets_at": "2026-12-10T00:00:00Z",
                 "scope": ["model": ["display_name": "Fable"]]],
            ],
        ])
        #expect(usage.windows.map(\.label) == ["5h", "Fable 7d"])
    }

    @Test("status-line rate_limits become Claude windows (QC-19)")
    func statusLine() {
        let usage = ClaudeNormalizer.statusLineToUsage([
            "five_hour": ["used_percentage": 23.5, "resets_at": 1_738_425_600],
            "seven_day": ["used_percentage": 41.2, "resets_at": 1_738_857_600],
        ])
        #expect(usage["five_hour"]?["utilization"] == .number(23.5))
        #expect(usage["five_hour"]?["resets_at"] == .string("2025-02-01T16:00:00.000Z"))
        #expect(ClaudeNormalizer.normalize(usage).windows.count == 2)
        #expect(ClaudeNormalizer.statusLineToUsage([:]) == .object([:]))
    }
}

@Suite("Normalize: quota-core CodexBar")
struct NormalizeCodexBarTests {
    @Test("windows by windowMinutes, missing slots left out (QC-09)")
    func codexBar() {
        let usage = CodexBarNormalizer.normalize([
            "provider": "codex",
            "usage": [
                "primary": ["usedPercent": 25, "windowMinutes": 300, "resetsAt": "2026-12-08T18:00:00Z"],
                "tertiary": ["usedPercent": 60, "windowMinutes": 10080],
            ],
        ])
        #expect(usage.windows.map(\.label) == ["5h", "7d"])
        #expect(usage.windows.map(\.remainingPercent) == [75, 40])
    }
}

@Suite("Normalize: quota-core colour and duration")
struct NormalizeColorTests {
    @Test("colour thresholds (QC-10)")
    func thresholds() {
        #expect(ColorState(remainingPercent: 100) == .green)
        #expect(ColorState(remainingPercent: 61) == .green)
        #expect(ColorState(remainingPercent: 60) == .yellow)
        #expect(ColorState(remainingPercent: 30) == .yellow)
        #expect(ColorState(remainingPercent: 29.9) == .orange)
        #expect(ColorState(remainingPercent: 10) == .orange)
        #expect(ColorState(remainingPercent: 9.9) == .red)
        #expect(ColorState(remainingPercent: 0) == .red)
        #expect(ColorState(remainingPercent: nil) == .grey)
    }

    @Test("time until reset (QC-11)")
    func duration() {
        #expect(DurationFormat.compact(45 * 60) == "45m")
        #expect(DurationFormat.compact(30) == "1m")
        #expect(DurationFormat.compact(3 * 3600 + 5 * 60) == "3h05")
        #expect(DurationFormat.compact(2 * 3600) == "2h")
        #expect(DurationFormat.compact(2 * 86400 + 3 * 3600) == "2d3h")
        #expect(DurationFormat.compact(0) == "0m")
        #expect(DurationFormat.compact(-0.005) == "0m")
        #expect(DurationFormat.compact(nil) == "—")
    }
}

/// The reference tests' `fresh()` provider: fetched a minute ago, a 5h window
/// with 80% left resetting in 2 hours and a 7d window with 15% left resetting in 3 days.
func freshSnapshot(fetchedAgo: TimeInterval = 60, error: String? = nil) -> ProviderSnapshot {
    ProviderSnapshot(
        windows: [
            UsageWindow(id: "a", label: "5h", minutes: 300, scope: nil, usedPercent: 20,
                        remainingPercent: 80, resetsAt: quotaNow.addingTimeInterval(2 * 3600)),
            UsageWindow(id: "b", label: "7d", minutes: 10080, scope: nil, usedPercent: 85,
                        remainingPercent: 15, resetsAt: quotaNow.addingTimeInterval(3 * 86400)),
        ],
        fetchedAt: quotaNow.addingTimeInterval(-fetchedAgo),
        error: error
    )
}

@Suite("Normalize: quota-core staleness and summary")
struct NormalizeStalenessTests {
    @Test("staleness: fresh, old, with an error, without data (QC-12)")
    func staleness() {
        #expect(Staleness.state(of: freshSnapshot(), now: quotaNow) == .fresh)
        #expect(Staleness.state(of: freshSnapshot(fetchedAgo: 31 * 60), now: quotaNow) == .stale(.old))
        #expect(Staleness.state(of: freshSnapshot(error: "network"), now: quotaNow) == .fresh)
        #expect(Staleness.state(of: nil, now: quotaNow).isStale)
    }

    @Test("the summary colour follows the window with the least left (QC-13)")
    func colourByLowest() {
        let summary = ProviderSummary(name: "Codex", snapshot: freshSnapshot(), now: quotaNow)
        #expect(summary.color == .orange)
        #expect(summary.text == "Codex  5h 80% 2h  7d 15% 3d")
    }

    @Test("offline and old: grey, marked ~, last values, never 100% (QC-14)")
    func offlineKeepsLastValues() {
        let summary = ProviderSummary(
            name: "Claude", snapshot: freshSnapshot(fetchedAgo: 40 * 60, error: "network"), now: quotaNow
        )
        #expect(summary.color == .grey)
        #expect(summary.text.contains("5h ~80%"))
        #expect(!summary.text.contains("100%"))
    }

    @Test("no data at all is N/A (QC-15)")
    func noData() {
        let summary = ProviderSummary(
            name: "Claude", snapshot: ProviderSnapshot(windows: [], error: "no_oauth_token"), now: quotaNow
        )
        #expect(summary.text == "Claude N/A")
    }

    @Test("a passed resetsAt is marked ~ and ignored for colour (QC-16)")
    func expiredWindow() {
        var snapshot = freshSnapshot()
        snapshot.windows[1].resetsAt = quotaNow.addingTimeInterval(-1)
        #expect(Staleness.isExpired(snapshot.windows[1], now: quotaNow))
        let summary = ProviderSummary(name: "Codex", snapshot: snapshot, now: quotaNow)
        #expect(summary.text.contains("7d ~15% —"))
        #expect(summary.color == .green)
    }
}

@Suite("Normalize: quota-core backoff")
struct NormalizeBackoffTests {
    @Test("after a 429: 5 minutes first, doubling, capped at an hour, Retry-After (QC-17)")
    func nextDelay() {
        #expect(Backoff.nextDelay(previous: nil) == Backoff.minimumInterval)
        #expect(Backoff.nextDelay(previous: Backoff.minimumInterval) == 2 * Backoff.minimumInterval)
        #expect(Backoff.nextDelay(previous: Backoff.maximumDelay) == Backoff.maximumDelay)
        #expect(Backoff.nextDelay(previous: nil, retryAfter: 1200) == 1200)
    }

    @Test("request rate limit (QC-18)")
    func mayRequest() {
        #expect(Backoff.mayRequest(nil, now: quotaNow))
        #expect(!Backoff.mayRequest(BackoffState(lastAttemptAt: quotaNow.addingTimeInterval(-60)), now: quotaNow))
        #expect(Backoff.mayRequest(BackoffState(lastAttemptAt: quotaNow.addingTimeInterval(-295)), now: quotaNow))
        #expect(!Backoff.mayRequest(BackoffState(backoffUntil: quotaNow.addingTimeInterval(1)), now: quotaNow))
    }
}

/// A file under helper/Fixtures.
func fixtureURL(_ name: String) -> URL {
    URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent() // LimitsCoreTests
        .deletingLastPathComponent() // Tests
        .deletingLastPathComponent() // helper
        .appendingPathComponent("Fixtures")
        .appendingPathComponent(name)
}
