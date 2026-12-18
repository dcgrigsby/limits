import Foundation
import Testing
@testable import LimitsCore

/// PushPolicy as a decision table: every trigger, the 5-minute minimum
/// interval, the 30-minute "Updated" lag, sleep, failures and blocks.
@Suite("Push policy")
struct PushPolicyTests {
    static let t0 = Date(timeIntervalSince1970: 1_796_900_000)
    static func at(_ seconds: TimeInterval) -> Date { t0.addingTimeInterval(seconds) }
    static let policy = PushPolicy()

    /// A display that showed hash "A", "Updated" at t0, pushed at t0.
    static func pushedA() -> PushState {
        var state = PushState()
        state.recordCollection(success: true)
        state.recordPush(hash: "A", updatedAt: t0, decidedAt: t0)
        return state
    }

    struct Row: Sendable, CustomTestStringConvertible {
        let name: String
        let state: PushState
        let hash: String
        let now: TimeInterval
        /// When the offered frame was drawn; a fresh render is drawn `now`.
        let drawn: TimeInterval
        let asleep: Bool
        let expected: PushDecision
        var testDescription: String { name }
    }

    static let rows: [Row] = {
        let full = ODRefreshMode.full
        var rows: [Row] = []
        func row(
            _ name: String, _ state: PushState, hash: String, now: TimeInterval, drawn: TimeInterval? = nil,
            asleep: Bool = false, _ expected: PushDecision
        ) {
            rows.append(Row(name: name, state: state, hash: hash, now: now, drawn: drawn ?? now, asleep: asleep, expected: expected))
        }

        // Nothing pushed yet.
        row("first frame ever is pushed", PushState(), hash: "A", now: 0, .push(.contentChanged, refresh: full))

        // Content change and the 5-minute minimum interval.
        row("unchanged content is skipped", pushedA(), hash: "A", now: 60, .skip(.unchanged))
        row("changed content 1 minute after a push waits", pushedA(), hash: "B", now: 60,
            .skip(.minimumInterval(until: at(300))))
        row("changed content 4:59 after a push waits", pushedA(), hash: "B", now: 299,
            .skip(.minimumInterval(until: at(300))))
        row("changed content exactly 5 minutes after a push is pushed", pushedA(), hash: "B", now: 300,
            .push(.contentChanged, refresh: full))
        row("changed content 10 minutes after a push is pushed", pushedA(), hash: "B", now: 600,
            .push(.contentChanged, refresh: full))
        row("a clock that moved backwards does not hold a change back", pushedA(), hash: "B", now: -120,
            .push(.contentChanged, refresh: full))

        // "Updated" lag.
        row("unchanged content 30 minutes after is still skipped", pushedA(), hash: "A", now: 1800, .skip(.unchanged))
        row("unchanged content over 30 minutes after is pushed", pushedA(), hash: "A", now: 1801,
            .push(.updatedLag, refresh: full))
        row("shown time over 30 minutes in the future is pushed", pushedA(), hash: "A", now: -1801,
            .push(.updatedLag, refresh: full))
        row("re-offering the frame already shown does not push for lag", pushedA(), hash: "A", now: 1801, drawn: 0,
            .skip(.unchanged))
        row("a frame itself over 30 minutes old does not push for lag", pushedA(), hash: "A", now: 3600, drawn: 1799,
            .skip(.unchanged))
        row("a frame drawn exactly 30 minutes ago ends the lag and is pushed", pushedA(), hash: "A", now: 3600, drawn: 1800,
            .push(.updatedLag, refresh: full))

        // Wake.
        var woke = pushedA()
        woke.recordWake()
        row("wake pushes unchanged content", woke, hash: "A", now: 60, .push(.wake, refresh: full))
        row("wake pushes inside the minimum interval", woke, hash: "B", now: 10, .push(.wake, refresh: full))
        row("wake while still asleep is not decided", woke, hash: "B", now: 600, asleep: true, .skip(.asleep))

        // First successful collection.
        var launched = PushState()
        launched.recordPush(hash: "N/A", updatedAt: t0, decidedAt: t0)
        var collected = launched
        collected.recordCollection(success: true)
        row("before any collection, a change waits for the interval", launched, hash: "A", now: 5,
            .skip(.minimumInterval(until: at(300))))
        row("first collection pushes inside the minimum interval", collected, hash: "A", now: 5,
            .push(.firstCollection, refresh: full))
        row("first collection is dropped when the display already shows it", collected, hash: "N/A", now: 5,
            .skip(.unchanged))
        var failedCollection = launched
        failedCollection.recordCollection(success: false)
        row("a failed collection is not a trigger", failedCollection, hash: "A", now: 5,
            .skip(.minimumInterval(until: at(300))))

        // Precedence when several triggers apply.
        var both = collected
        both.recordWake()
        row("wake names itself before the first collection", both, hash: "A", now: 5, .push(.wake, refresh: full))
        row("a change names itself before the lag", pushedA(), hash: "B", now: 3600, .push(.contentChanged, refresh: full))

        // Sleep: no decision for any trigger.
        row("asleep: changed content", pushedA(), hash: "B", now: 600, asleep: true, .skip(.asleep))
        row("asleep: lagging time", pushedA(), hash: "A", now: 7200, asleep: true, .skip(.asleep))
        row("asleep: first frame ever", PushState(), hash: "A", now: 0, asleep: true, .skip(.asleep))
        row("asleep: first collection", collected, hash: "A", now: 5, asleep: true, .skip(.asleep))

        // Failures.
        var failed = pushedA()
        failed.recordFailure(decidedAt: at(600))
        row("after a failure, a change waits 5 minutes from the failure", failed, hash: "B", now: 660,
            .skip(.retryWait(until: at(900))))
        var failedLate = pushedA()
        failedLate.recordFailure(decidedAt: at(1900))
        row("after a failure, a lagging time waits too", failedLate, hash: "A", now: 2000,
            .skip(.retryWait(until: at(2200))))
        row("5 minutes after a failure, the change is retried", failed, hash: "B", now: 900,
            .push(.contentChanged, refresh: full))
        var failedWake = failed
        failedWake.recordWake()
        row("after a failure, even wake waits", failedWake, hash: "B", now: 660, .skip(.retryWait(until: at(900))))
        row("after a failure with nothing due, the skip is plain", failed, hash: "A", now: 660, .skip(.unchanged))

        // Security refusals.
        var blocked = pushedA()
        blocked.recordFailure(decidedAt: at(600), securityRefusal: true)
        row("a security refusal blocks every trigger", blocked, hash: "B", now: 7200, .skip(.blocked))
        var unblocked = blocked
        unblocked.clearBlock()
        row("clearing the block resumes pushing", unblocked, hash: "B", now: 660, .push(.contentChanged, refresh: full))

        return rows
    }()

    @Test("Decision table", arguments: rows)
    func decisionTable(_ row: Row) {
        let decision = Self.policy.decide(
            contentHash: row.hash, updatedAt: Self.at(row.drawn), now: Self.at(row.now), isAsleep: row.asleep,
            state: row.state)
        #expect(decision == row.expected, "\(row.name)")
    }

    @Test("Every trigger appears in the decision table")
    func everyTriggerCovered() {
        let triggers = Set(Self.rows.compactMap { row -> PushTrigger? in
            if case .push(let trigger, _) = row.expected { trigger } else { nil }
        })
        #expect(triggers == Set(PushTrigger.allCases).subtracting([.departure]))
    }

    @Test("Every push in v1 is a full refresh")
    func alwaysFullRefresh() {
        for row in Self.rows {
            if case .push(_, let refresh) = row.expected { #expect(refresh == .full) }
        }
        #expect(PushPolicy.standard.refresh == .full)
        #expect(PushPolicy.standard.minimumInterval == 5 * 60)
        #expect(PushPolicy.standard.maximumUpdatedLag == 30 * 60)
    }

    @Test("A successful push clears wake, first collection and the failure")
    func pushClearsPending() {
        var state = PushState()
        state.recordWake()
        state.recordCollection(success: true)
        state.recordFailure(decidedAt: Self.t0)
        state.recordPush(hash: "A", updatedAt: Self.at(10), decidedAt: Self.at(5))
        #expect(!state.wakePending)
        #expect(!state.firstCollectionPending)
        #expect(state.lastFailureAt == nil)
        #expect(state.lastPushAt == Self.at(5))
        #expect(state.shownUpdatedAt == Self.at(10))
        #expect(state.lastPushedHash == "A")
    }

    @Test("A push clears only the triggers pending when it was decided")
    func pushClearsOnlyCoveredTriggers() {
        var state = PushState()
        let covering = state.pending
        state.recordWake()
        state.recordCollection(success: true)
        state.recordPush(hash: "A", updatedAt: Self.t0, decidedAt: Self.t0, covering: covering)
        #expect(state.wakePending)
        #expect(state.firstCollectionPending)

        // A second wake during an upload decided for the first one stays pending too.
        let afterFirstWake = state.pending
        state.recordWake()
        state.recordPush(hash: "A", updatedAt: Self.at(1), decidedAt: Self.at(1), covering: afterFirstWake)
        #expect(state.wakePending)
        #expect(!state.firstCollectionPending)

        state.recordPush(hash: "A", updatedAt: Self.at(2), decidedAt: Self.at(2), covering: state.pending)
        #expect(!state.wakePending)
    }

    @Test("An unchanged skip spends the first-collection trigger")
    func unchangedSpendsFirstCollection() {
        var state = PushState()
        state.recordPush(hash: "A", updatedAt: Self.t0, decidedAt: Self.t0)
        state.recordCollection(success: true)
        #expect(Self.policy.decide(contentHash: "A", updatedAt: Self.at(60), now: Self.at(60), isAsleep: false, state: state)
            == .skip(.unchanged))
        state.recordUnchanged()
        #expect(!state.firstCollectionPending)
        #expect(Self.policy.decide(contentHash: "B", updatedAt: Self.at(120), now: Self.at(120), isAsleep: false, state: state)
            == .skip(.minimumInterval(until: Self.at(300))))
    }

    @Test("Only the first successful collection is a trigger")
    func onlyFirstCollection() {
        var state = PushState()
        state.recordCollection(success: true)
        state.recordPush(hash: "A", updatedAt: Self.t0, decidedAt: Self.t0)
        state.recordCollection(success: true)
        #expect(!state.firstCollectionPending)
    }

    @Test("Forgetting the display makes the next frame a change")
    func forgetDisplay() {
        var state = Self.pushedA()
        state.recordFailure(decidedAt: Self.at(1), securityRefusal: true)
        state.forgetDisplay()
        #expect(Self.policy.decide(contentHash: "A", updatedAt: Self.at(2), now: Self.at(2), isAsleep: false, state: state)
            == .push(.contentChanged, refresh: .full))
    }

    @Test("Skip reasons say when to ask again")
    func retryAt() {
        #expect(PushSkipReason.minimumInterval(until: Self.t0).retryAt == Self.t0)
        #expect(PushSkipReason.retryWait(until: Self.t0).retryAt == Self.t0)
        #expect(PushSkipReason.asleep.retryAt == nil)
        #expect(PushSkipReason.unchanged.retryAt == nil)
        #expect(PushSkipReason.blocked.retryAt == nil)
    }
}
