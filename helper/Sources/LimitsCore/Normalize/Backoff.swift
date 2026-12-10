import Foundation

/// How often a provider may be asked, and how long to wait after a 429.
/// Ported from `nextBackoff` and `mayRequest` in touchbar-layers' `quota-core.mjs`.
public enum Backoff {
    /// Requests are at least 5 minutes apart; this is also the first wait after a 429.
    public static let minimumInterval: TimeInterval = 5 * 60
    /// The wait after repeated 429s doubles up to 60 minutes.
    public static let maximumDelay: TimeInterval = 60 * 60
    /// A collector on an exact 5-minute timer would otherwise skip every other cycle.
    public static let slack: TimeInterval = 15

    /// The next wait after a 429: 5 minutes the first time, then double the
    /// previous wait up to 60 minutes, but never less than `Retry-After`
    /// (itself capped at 60 minutes).
    public static func nextDelay(previous: TimeInterval?, retryAfter: TimeInterval? = nil) -> TimeInterval {
        let doubled = previous.map { $0 > 0 ? min($0 * 2, maximumDelay) : minimumInterval } ?? minimumInterval
        let requested = retryAfter.map { $0 > 0 && $0.isFinite ? min($0, maximumDelay) : 0 } ?? 0
        return max(doubled, requested)
    }

    /// Whether a request may go out now: not inside a 429 wait, and at least
    /// `minimumInterval - slack` since the last attempt.
    public static func mayRequest(_ state: BackoffState?, now: Date) -> Bool {
        guard let state else { return true }
        if let until = state.backoffUntil, now < until { return false }
        if let last = state.lastAttemptAt, now.timeIntervalSince(last) < minimumInterval - slack { return false }
        return true
    }

    /// Reads an HTTP `Retry-After` header: delay-seconds or an HTTP date.
    /// Returns seconds from `now`, or `nil` when absent or unreadable.
    public static func retryAfterSeconds(header: String?, now: Date) -> TimeInterval? {
        guard let text = header?.trimmingCharacters(in: .whitespaces), !text.isEmpty else { return nil }
        if let seconds = Double(text), seconds.isFinite { return max(0, seconds) }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "GMT")
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        guard let date = formatter.date(from: text) else { return nil }
        return max(0, date.timeIntervalSince(now))
    }
}

/// Per-provider request timing, kept with the snapshot so limits survive restarts.
public struct BackoffState: Sendable, Hashable, Codable {
    /// When the provider was last asked, successfully or not.
    public var lastAttemptAt: Date?
    /// No request before this time, after a 429.
    public var backoffUntil: Date?
    /// The last 429 wait, which the next one doubles.
    public var lastDelay: TimeInterval?

    public init(lastAttemptAt: Date? = nil, backoffUntil: Date? = nil, lastDelay: TimeInterval? = nil) {
        self.lastAttemptAt = lastAttemptAt
        self.backoffUntil = backoffUntil
        self.lastDelay = lastDelay
    }

    /// Records an attempt that was not rate-limited; the 429 wait starts over.
    public func recordingAttempt(at now: Date) -> BackoffState {
        BackoffState(lastAttemptAt: now, backoffUntil: nil, lastDelay: nil)
    }

    /// Records a 429 at `now`, honouring `retryAfter` seconds when given.
    public func recordingRateLimit(at now: Date, retryAfter: TimeInterval? = nil) -> BackoffState {
        let delay = Backoff.nextDelay(previous: lastDelay, retryAfter: retryAfter)
        return BackoffState(lastAttemptAt: now, backoffUntil: now.addingTimeInterval(delay), lastDelay: delay)
    }
}
