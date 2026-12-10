import Foundation

/// Whether a provider's numbers can still be trusted, and whether a window
/// has already reset. Ported from `providerState`, `timeToReset` and
/// `windowExpired` in touchbar-layers' `quota-core.mjs`.
public enum Staleness {
    /// Data older than this is stale: 30 minutes.
    public static let defaultStaleAfter: TimeInterval = 30 * 60

    public enum State: Sendable, Hashable {
        case fresh
        case stale(Reason)

        public var isStale: Bool {
            if case .stale = self { return true }
            return false
        }
    }

    public enum Reason: Sendable, Hashable {
        /// There are no windows; carries the last error, if any.
        case noData(lastError: String?)
        /// The windows are older than the stale limit, or have no fetch time.
        case old
    }

    /// A provider is stale when it has no windows or its windows are older
    /// than `staleAfter`. A failed poll on its own does not make fresh data
    /// stale: the last values stay on screen.
    public static func state(
        of snapshot: ProviderSnapshot?,
        now: Date,
        staleAfter: TimeInterval = defaultStaleAfter
    ) -> State {
        guard let snapshot, !snapshot.windows.isEmpty else {
            return .stale(.noData(lastError: snapshot?.error))
        }
        guard let fetchedAt = snapshot.fetchedAt,
              now.timeIntervalSince(fetchedAt) <= staleAfter else { return .stale(.old) }
        return .fresh
    }

    /// Time left until the window resets; negative once it has passed, `nil` when unknown.
    public static func timeToReset(_ window: UsageWindow, now: Date) -> TimeInterval? {
        window.resetsAt.map { $0.timeIntervalSince(now) }
    }

    /// True once the window's reset time has passed: its percentage no longer applies.
    public static func isExpired(_ window: UsageWindow, now: Date) -> Bool {
        guard let remaining = timeToReset(window, now: now) else { return false }
        return remaining <= 0
    }
}
