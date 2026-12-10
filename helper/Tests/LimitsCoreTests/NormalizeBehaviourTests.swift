import Foundation
@testable import LimitsCore
import Testing

// Behaviour Limits relies on beyond the reference test file: the bead's
// acceptance criteria, clamping, rounding, ordering, timestamp parsing and
// the backoff state helpers.

@Suite("Normalize: acceptance criteria")
struct NormalizeAcceptanceTests {
    @Test("the Codex fixture is one 7d window, 24% left, resetting 2026-12-10T07:38:22Z")
    func codexFixture() throws {
        let usage = try CodexNormalizer.normalize(data: Data(contentsOf: fixtureURL("codex-app-server.sanitized.json")))
        let window = try #require(usage.windows.first)
        #expect(usage.windows.count == 1)
        #expect(window.id == "codex:10080")
        #expect(window.label == "7d")
        #expect(window.minutes == 10080)
        #expect(window.scope == nil)
        #expect(window.usedPercent == 76)
        #expect(window.remainingPercent == 24)
        #expect(window.resetsAt == iso("2026-12-10T07:38:22Z"))
    }

    @Test("a provider with no data is stale, with its last error")
    func noDataIsStale() {
        #expect(Staleness.state(of: nil, now: quotaNow) == .stale(.noData(lastError: nil)))
        #expect(Staleness.state(of: ProviderSnapshot(), now: quotaNow) == .stale(.noData(lastError: nil)))
        #expect(Staleness.state(of: ProviderSnapshot(error: "no_oauth_token"), now: quotaNow)
            == .stale(.noData(lastError: "no_oauth_token")))
        #expect(Staleness.state(of: ProviderSnapshot(windows: freshSnapshot().windows), now: quotaNow) == .stale(.old))
    }

    @Test("an expired window is detectable; one without a reset time never expires")
    func expiry() {
        var window = freshSnapshot().windows[0]
        #expect(!Staleness.isExpired(window, now: quotaNow))
        window.resetsAt = quotaNow
        #expect(Staleness.isExpired(window, now: quotaNow))
        #expect(Staleness.timeToReset(window, now: quotaNow.addingTimeInterval(10)) == -10)
        window.resetsAt = nil
        #expect(!Staleness.isExpired(window, now: quotaNow))
        #expect(Staleness.timeToReset(window, now: quotaNow) == nil)
    }

    @Test("exactly 30 minutes old is still fresh; a moment later is stale")
    func staleBoundary() {
        #expect(Staleness.state(of: freshSnapshot(fetchedAgo: 30 * 60), now: quotaNow) == .fresh)
        #expect(Staleness.state(of: freshSnapshot(fetchedAgo: 30 * 60 + 1), now: quotaNow) == .stale(.old))
        #expect(Staleness.state(of: freshSnapshot(fetchedAgo: 600), now: quotaNow, staleAfter: 300) == .stale(.old))
    }
}

@Suite("Normalize: window rules")
struct NormalizeWindowRuleTests {
    @Test("labels for other lengths")
    func otherLabels() {
        #expect(Windows.label(minutes: 2880) == "2d")
        #expect(Windows.label(minutes: 60) == "1h")
        #expect(Windows.label(minutes: 90) == "90m")
        #expect(Windows.label(minutes: 0) == "0d")
    }

    @Test("used percent is clamped to 0...100 and remaining is rounded to 0.1")
    func clampAndRound() throws {
        let over = try #require(Windows.make(id: "x", minutes: 300, usedPercent: 140, resetsAt: nil))
        #expect(over.usedPercent == 100)
        #expect(over.remainingPercent == 0)
        let under = try #require(Windows.make(id: "x", minutes: 300, usedPercent: -5, resetsAt: nil))
        #expect(under.usedPercent == 0)
        #expect(under.remainingPercent == 100)
        let fraction = try #require(Windows.make(id: "x", minutes: 300, usedPercent: 33.333, resetsAt: nil))
        #expect(fraction.remainingPercent == 66.7)
        // 87.75 is exact in binary, so this checks that halves round up, as Math.round does.
        let half = try #require(Windows.make(id: "x", minutes: 300, usedPercent: 12.25, resetsAt: nil))
        #expect(half.remainingPercent == 87.8)
    }

    @Test("numeric strings count; booleans, empty strings and null do not")
    func usedPercentInputs() {
        #expect(Windows.make(id: "x", minutes: 300, usedPercent: "42", resetsAt: nil)?.usedPercent == 42)
        #expect(Windows.make(id: "x", minutes: 300, usedPercent: "", resetsAt: nil) == nil)
        #expect(Windows.make(id: "x", minutes: 300, usedPercent: true, resetsAt: nil) == nil)
        #expect(Windows.make(id: "x", minutes: 300, usedPercent: .null, resetsAt: nil) == nil)
        #expect(Windows.make(id: "x", minutes: 300, usedPercent: nil, resetsAt: nil) == nil)
    }

    @Test("deduplication keeps the first window with each id")
    func dedupe() throws {
        let first = try #require(Windows.make(id: "a", minutes: 300, usedPercent: 10, resetsAt: nil))
        let second = try #require(Windows.make(id: "a", minutes: 300, usedPercent: 90, resetsAt: nil))
        #expect(Windows.deduplicated([first, second]) == [first])
    }

    @Test("unscoped first, then by length, unknown length last, ties stable")
    func sortOrder() throws {
        func make(_ id: String, _ minutes: Int?, _ scope: String?) throws -> UsageWindow {
            try #require(Windows.make(id: id, minutes: minutes, usedPercent: 1, resetsAt: nil, scope: scope))
        }
        let sorted = Windows.sorted([
            try make("scoped-5h", 300, "Opus"),
            try make("unknown", nil, nil),
            try make("7d", 10080, nil),
            try make("tie-1", 300, nil),
            try make("tie-2", 300, nil),
            try make("empty-scope", 60, ""),
        ])
        #expect(sorted.map(\.id) == ["empty-scope", "tie-1", "tie-2", "7d", "unknown", "scoped-5h"])
    }
}

@Suite("Normalize: provider shapes")
struct NormalizeShapeTests {
    @Test("Codex: a scoped bucket without a name uses its limit ID; plan comes from the first bucket that has one")
    func codexScopes() {
        let usage = CodexNormalizer.normalize([
            "rateLimitsByLimitId": [
                "zeta": ["primary": ["usedPercent": 5, "windowDurationMins": 300], "planType": "pro"],
                "codex": ["primary": ["usedPercent": 1, "windowDurationMins": 300], "planType": nil],
            ],
        ])
        #expect(usage.windows.map(\.label) == ["5h", "zeta 5h"])
        #expect(usage.windows.map(\.id) == ["codex:300", "zeta:300"])
        #expect(usage.plan == "pro")
    }

    @Test("Codex: a window with no length uses its slot in the id and sorts last")
    func codexNoLength() {
        let usage = CodexNormalizer.normalize([
            "rateLimits": [
                "primary": ["usedPercent": 5],
                "secondary": ["usedPercent": 6, "windowDurationMins": 300, "resetsAt": "1796888302"],
            ],
        ])
        #expect(usage.windows.map(\.id) == ["codex:300", "codex:primary"])
        #expect(usage.windows.map(\.label) == ["5h", "?"])
        #expect(usage.windows.first?.resetsAt == iso("2026-12-10T07:38:22Z"))
    }

    @Test("Codex: an empty rateLimitsByLimitId falls back to rateLimits")
    func codexEmptyMap() {
        let usage = CodexNormalizer.normalize([
            "rateLimitsByLimitId": [:],
            "rateLimits": ["limitId": "codex", "primary": ["usedPercent": 30, "windowDurationMins": 10080], "planType": "plus"],
        ])
        #expect(usage.windows.map(\.remainingPercent) == [70])
        #expect(usage.plan == "plus")
    }

    @Test("Claude: unfamiliar keys with a utilization are kept under their own name")
    func claudeUnknownKey() {
        let usage = ClaudeNormalizer.normalize([
            "seven_day_oauth_apps": ["utilization": 10, "resets_at": nil],
            "monthly_spend": ["utilization": 20, "resets_at": ""],
            "five_hour": ["utilization": 50, "resets_at": "not a date"],
        ])
        #expect(usage.windows.map(\.label) == ["5h", "Oauth Apps 7d", "Monthly Spend ?"])
        #expect(usage.windows.allSatisfy { $0.resetsAt == nil })
        #expect(usage.windows.map(\.scope) == [nil, "oauth_apps", "monthly_spend"])
    }

    @Test("Claude: limits[] reads the alternative field names")
    func claudeLimitFields() {
        let usage = ClaudeNormalizer.normalize([
            "limits": [
                ["kind": "WEEKLY", "used_percentage": 10, "resetsAt": "2026-12-10T00:00:00Z",
                 "scope": ["model": ["name": "opus"]]],
                ["kind": "custom", "usedPercent": 20, "windowMinutes": 120],
                ["kind": "5h", "utilization": nil],
                "not an object",
            ],
        ])
        #expect(usage.windows.map(\.label) == ["2h", "opus 7d"])
        #expect(usage.windows.map(\.id) == ["claude:limits:custom:", "claude:limits:WEEKLY:opus"])
        #expect(usage.windows.last?.resetsAt == iso("2026-12-10T00:00:00Z"))
    }

    @Test("Claude: the status line ignores windows without a numeric used_percentage")
    func statusLineGaps() {
        let usage = ClaudeNormalizer.statusLineToUsage([
            "five_hour": ["used_percentage": "12", "resets_at": 1],
            "seven_day": ["used_percentage": 3],
        ])
        #expect(usage == ["seven_day": ["utilization": 3, "resets_at": nil]])
        let windows = ClaudeNormalizer.normalize(statusLineRateLimits: [
            "five_hour": ["used_percentage": 17, "resets_at": 1_796_888_302],
        ]).windows
        #expect(windows.map(\.label) == ["5h"])
        #expect(windows.first?.remainingPercent == 83)
        #expect(windows.first?.resetsAt == iso("2026-12-10T07:38:22Z"))
    }

    @Test("pretty scope names")
    func prettyScope() {
        #expect(ClaudeNormalizer.prettyScope("opus") == "Opus")
        #expect(ClaudeNormalizer.prettyScope("oauth_apps") == "Oauth Apps")
        #expect(ClaudeNormalizer.prettyScope("opus-4.5") == "Opus-4.5")
    }

    @Test("timestamps: ISO 8601 variants, Unix seconds, and junk")
    func timestamps() {
        #expect(Timestamps.fromISO8601("2026-12-08T18:00:00.123456+00:00").map(Timestamps.iso8601) == "2026-12-08T18:00:00.123Z")
        #expect(Timestamps.fromISO8601("2026-12-08T18:00:00-05:30") == iso("2026-12-08T23:30:00Z"))
        #expect(Timestamps.fromISO8601("2026-12-08") == iso("2026-12-08T00:00:00Z"))
        #expect(Timestamps.fromISO8601(.number(1_796_888_302)) == iso("2026-12-10T07:38:22Z"))
        #expect(Timestamps.fromISO8601(.number(0)) == nil)
        #expect(Timestamps.fromISO8601("") == nil)
        #expect(Timestamps.fromISO8601(nil) == nil)
        #expect(Timestamps.fromUnixSeconds(.null) == nil)
        #expect(Timestamps.iso8601(iso("2026-12-10T07:38:22Z")) == "2026-12-10T07:38:22.000Z")
    }

    @Test("JSONValue keeps booleans and numbers apart")
    func jsonDecoding() throws {
        let value = try JSONValue(data: Data(#"{"a":true,"b":1,"c":null,"d":[1.5,"x"]}"#.utf8))
        #expect(value["a"] == .bool(true))
        #expect(value["b"] == .number(1))
        #expect(value["c"] == .null)
        #expect(value["d"] == [1.5, "x"])
        #expect(value["missing"] == nil)
    }
}

@Suite("Normalize: backoff state")
struct NormalizeBackoffStateTests {
    @Test("Retry-After above an hour is capped; a zero or negative value is ignored")
    func retryAfterBounds() {
        #expect(Backoff.nextDelay(previous: nil, retryAfter: 7200) == Backoff.maximumDelay)
        #expect(Backoff.nextDelay(previous: nil, retryAfter: 0) == Backoff.minimumInterval)
        #expect(Backoff.nextDelay(previous: 20 * 60, retryAfter: -1) == 40 * 60)
        #expect(Backoff.nextDelay(previous: 0) == Backoff.minimumInterval)
    }

    @Test("the 15-second slack and the end of a 429 wait")
    func slackAndWaitEnd() {
        #expect(!Backoff.mayRequest(BackoffState(lastAttemptAt: quotaNow.addingTimeInterval(-284)), now: quotaNow))
        #expect(Backoff.mayRequest(BackoffState(lastAttemptAt: quotaNow.addingTimeInterval(-285)), now: quotaNow))
        #expect(Backoff.mayRequest(BackoffState(backoffUntil: quotaNow), now: quotaNow))
    }

    @Test("recording 429s doubles the wait; a normal attempt resets it")
    func recording() {
        var state = BackoffState().recordingRateLimit(at: quotaNow)
        #expect(state.lastDelay == 300)
        #expect(state.backoffUntil == quotaNow.addingTimeInterval(300))
        state = state.recordingRateLimit(at: quotaNow)
        #expect(state.lastDelay == 600)
        state = state.recordingRateLimit(at: quotaNow, retryAfter: 1800)
        #expect(state.lastDelay == 1800)
        #expect(!Backoff.mayRequest(state, now: quotaNow.addingTimeInterval(1799)))
        #expect(Backoff.mayRequest(state, now: quotaNow.addingTimeInterval(1800)))
        state = state.recordingAttempt(at: quotaNow)
        #expect(state == BackoffState(lastAttemptAt: quotaNow))
    }

    @Test("Retry-After headers: seconds, an HTTP date, and junk")
    func retryAfterHeader() {
        #expect(Backoff.retryAfterSeconds(header: "120", now: quotaNow) == 120)
        #expect(Backoff.retryAfterSeconds(header: "Tue, 08 Dec 2026 16:10:00 GMT", now: quotaNow) == 600)
        #expect(Backoff.retryAfterSeconds(header: "Tue, 08 Dec 2026 15:00:00 GMT", now: quotaNow) == 0)
        #expect(Backoff.retryAfterSeconds(header: "soon", now: quotaNow) == nil)
        #expect(Backoff.retryAfterSeconds(header: nil, now: quotaNow) == nil)
    }
}
