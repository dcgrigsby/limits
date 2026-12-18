import Foundation

/// Why a frame goes to the display. When several apply at once, the decision
/// names the first in this order.
public enum PushTrigger: String, Sendable, Hashable, CaseIterable, CustomStringConvertible {
    /// The Mac woke up: the screen's "Updated" time is from before the sleep.
    case wake
    /// The first successful collection since launch.
    case firstCollection
    /// What the dashboard shows changed (its content hash differs from the
    /// one on the display, or nothing has been pushed yet).
    case contentChanged
    /// The "Updated" time on the display is more than 30 minutes behind, and
    /// the frame on offer would bring it within 30 minutes.
    case updatedLag
    /// Limits is about to stop updating the display (the Mac is going to
    /// sleep, or Limits is quitting): the all-stale screen goes out at once.
    /// `PushCoordinator.pushNow` sends it; the policy never decides it.
    case departure

    public var description: String {
        switch self {
        case .wake: "after wake"
        case .firstCollection: "after the first collection"
        case .contentChanged: "content changed"
        case .updatedLag: "\"Updated\" time behind"
        case .departure: "before sleep or quit"
        }
    }
}

/// Why nothing goes to the display right now.
public enum PushSkipReason: Sendable, Hashable {
    /// The Mac is asleep. No decision is made; pending triggers wait for wake.
    case asleep
    /// The display already shows this content and nothing else is due.
    case unchanged
    /// The content changed, but the last push was under 5 minutes ago.
    /// Ask again at `until`.
    case minimumInterval(until: Date)
    /// The last attempt failed under 5 minutes ago. Ask again at `until`.
    case retryWait(until: Date)
    /// The display refused for a security reason (claim mode, claimed,
    /// encrypted). Pushing stops until the user deals with it and the
    /// coordinator's block is cleared.
    case blocked

    /// When asking again could give a different answer, if the policy knows.
    public var retryAt: Date? {
        switch self {
        case .minimumInterval(let until), .retryWait(let until): until
        case .asleep, .unchanged, .blocked: nil
        }
    }
}

/// What `PushPolicy.decide` concluded.
public enum PushDecision: Sendable, Hashable {
    /// Upload the frame now, with this refresh mode.
    case push(PushTrigger, refresh: ODRefreshMode)
    /// Leave the display as it is.
    case skip(PushSkipReason)
}

/// What the push policy remembers between decisions. Only the coordinator
/// changes it, through the `record…` methods.
public struct PushState: Sendable, Hashable {
    /// When the last successful push was decided (not when its upload ended,
    /// which can be minutes later), so a 5-minute collector does not miss
    /// every other cycle.
    public var lastPushAt: Date?
    /// The content hash on the display.
    public var lastPushedHash: String?
    /// The "Updated" time the display shows.
    public var shownUpdatedAt: Date?
    /// When the last attempt failed, if it failed after the last success.
    public var lastFailureAt: Date?
    /// The Mac woke and no push has succeeded since.
    public var wakePending = false
    /// Counts wakes, so a push decided before a wake does not clear it.
    public private(set) var wakeCount = 0
    /// The first successful collection happened and no push has succeeded since.
    public var firstCollectionPending = false
    /// Whether any collection has succeeded since launch.
    public var hasCollected = false
    /// The display refused for a security reason; no pushes until cleared.
    public var blocked = false

    public init() {}

    /// The triggers pending when a decision is made. A push clears only
    /// these, so a trigger raised while its upload runs stays pending.
    public struct Pending: Sendable, Hashable {
        public var wakeCount: Int
        public var wake: Bool
        public var firstCollection: Bool
    }

    /// The triggers pending now, to pass to `recordPush(…covering:)`.
    public var pending: Pending {
        Pending(wakeCount: wakeCount, wake: wakePending, firstCollection: firstCollectionPending)
    }

    /// The Mac woke from sleep.
    public mutating func recordWake() {
        wakePending = true
        wakeCount += 1
    }

    /// A collection finished. Only the first success since launch is a trigger.
    public mutating func recordCollection(success: Bool) {
        guard success, !hasCollected else { return }
        hasCollected = true
        firstCollectionPending = true
    }

    /// An upload decided at `decidedAt` succeeded: the display now shows
    /// `hash` with the "Updated" time `updatedAt`.
    ///
    /// The push clears the triggers in `covering`, the `pending` snapshot
    /// taken when the push was decided. A wake or first collection recorded
    /// after that snapshot stays pending. With no snapshot, the push covers
    /// every trigger pending now.
    public mutating func recordPush(hash: String, updatedAt: Date, decidedAt: Date, covering: Pending? = nil) {
        let covered = covering ?? pending
        lastPushAt = decidedAt
        lastPushedHash = hash
        shownUpdatedAt = updatedAt
        lastFailureAt = nil
        if covered.wake, covered.wakeCount == wakeCount { wakePending = false }
        if covered.firstCollection { firstCollectionPending = false }
    }

    /// The policy skipped a frame as `.unchanged`: the display already shows
    /// it. A pending first-collection trigger is spent, so a later change
    /// waits for the minimum interval like any other.
    public mutating func recordUnchanged() {
        firstCollectionPending = false
    }

    /// An upload decided at `decidedAt` failed. Pending triggers stay pending.
    /// A security refusal blocks pushing until `clearBlock()`.
    public mutating func recordFailure(decidedAt: Date, securityRefusal: Bool = false) {
        lastFailureAt = decidedAt
        if securityRefusal { blocked = true }
    }

    /// The user dealt with a security refusal (for example by re-pairing).
    public mutating func clearBlock() {
        blocked = false
        lastFailureAt = nil
    }

    /// The display was paired again or replaced: nothing is known about what
    /// it shows, so the next frame counts as changed.
    public mutating func forgetDisplay() {
        lastPushAt = nil
        lastPushedHash = nil
        shownUpdatedAt = nil
        lastFailureAt = nil
        blocked = false
    }
}

/// When to send a new frame to the display (plan, "Data flow", step 3).
///
/// - Push when the content hash changes and at least 5 minutes have passed
///   since the last push.
/// - Push right after wake and after the first successful collection, without
///   waiting for the 5 minutes. The first-collection push is dropped when the
///   display already shows that exact content.
/// - Push when the "Updated" time on the display is more than 30 minutes
///   behind, but only when the frame on offer is itself within 30 minutes of
///   now: re-sending an equally old frame would not help, and would refresh
///   the panel on every evaluation.
/// - Never push while the Mac is asleep.
/// - After a failed attempt, wait 5 minutes before the next one, whatever the
///   trigger. After a security refusal, stop until the block is cleared.
/// - v1 always uses a full refresh.
///
/// The policy is a pure function of its inputs; the clock and the sleep state
/// come from the caller.
public struct PushPolicy: Sendable, Hashable {
    /// Content-change pushes, and attempts after a failure, are at least this far apart.
    public var minimumInterval: TimeInterval
    /// Push when the shown "Updated" time is more than this far from now.
    public var maximumUpdatedLag: TimeInterval
    /// The refresh mode for every push. v1: always `.full`.
    public var refresh: ODRefreshMode

    public static let defaultMinimumInterval: TimeInterval = 5 * 60
    public static let defaultMaximumUpdatedLag: TimeInterval = 30 * 60

    public init(
        minimumInterval: TimeInterval = PushPolicy.defaultMinimumInterval,
        maximumUpdatedLag: TimeInterval = PushPolicy.defaultMaximumUpdatedLag,
        refresh: ODRefreshMode = .full
    ) {
        self.minimumInterval = minimumInterval
        self.maximumUpdatedLag = maximumUpdatedLag
        self.refresh = refresh
    }

    public static let standard = PushPolicy()

    /// Decides whether a frame with `contentHash`, drawn at `updatedAt`, goes
    /// to the display.
    public func decide(
        contentHash: String, updatedAt: Date, now: Date, isAsleep: Bool, state: PushState
    ) -> PushDecision {
        if isAsleep { return .skip(.asleep) }
        if state.blocked { return .skip(.blocked) }

        let changed = state.lastPushedHash != contentHash
        // The lag counts only when pushing this frame would end it.
        let shownLagging = state.shownUpdatedAt.map { isLagging($0, now: now) } ?? false
        let lagging = shownLagging && !isLagging(updatedAt, now: now)
        // The first-collection push adds nothing when the display already shows this content.
        let firstCollection = state.firstCollectionPending && changed

        let trigger: PushTrigger
        if state.wakePending {
            trigger = .wake
        } else if firstCollection {
            trigger = .firstCollection
        } else if changed {
            trigger = .contentChanged
        } else if lagging {
            trigger = .updatedLag
        } else {
            return .skip(.unchanged)
        }

        if let failedAt = state.lastFailureAt, let until = notBefore(failedAt, now: now) {
            return .skip(.retryWait(until: until))
        }
        if trigger == .contentChanged, let pushedAt = state.lastPushAt, let until = notBefore(pushedAt, now: now) {
            return .skip(.minimumInterval(until: until))
        }
        return .push(trigger, refresh: refresh)
    }

    /// Whether an "Updated" time is more than the maximum lag from `now`,
    /// in either direction.
    private func isLagging(_ updatedAt: Date, now: Date) -> Bool {
        abs(now.timeIntervalSince(updatedAt)) > maximumUpdatedLag
    }

    /// When the minimum interval after `last` ends, or `nil` if it already
    /// has. A clock that moved backwards does not hold pushes back.
    private func notBefore(_ last: Date, now: Date) -> Date? {
        let elapsed = now.timeIntervalSince(last)
        guard elapsed >= 0, elapsed < minimumInterval else { return nil }
        return last.addingTimeInterval(minimumInterval)
    }
}
