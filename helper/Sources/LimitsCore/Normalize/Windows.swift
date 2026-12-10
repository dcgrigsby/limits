import Foundation

/// Shared window rules from touchbar-layers' `quota-core.mjs`: labels,
/// clamping, rounding, deduplication and sort order.
public enum Windows {
    /// A label from the window's length: 300 minutes is `5h`, 10080 is `7d`,
    /// otherwise whole days (`Nd`), whole hours (`Nh`) or minutes (`Nm`).
    /// An unknown length is `?`.
    public static func label(minutes: Int?) -> String {
        guard let minutes else { return "?" }
        if minutes == 300 { return "5h" }
        if minutes == 10080 { return "7d" }
        if minutes % 1440 == 0 { return "\(minutes / 1440)d" }
        if minutes % 60 == 0 { return "\(minutes / 60)h" }
        return "\(minutes)m"
    }

    /// Clamps a percentage to 0...100.
    public static func clampPercent(_ value: Double) -> Double {
        max(0, min(100, value))
    }

    /// Percent left for a used percentage: `100 - used`, clamped, rounded to 0.1.
    public static func remainingPercent(used: Double) -> Double {
        ((100 - clampPercent(used)) * 10).rounded(.toNearestOrAwayFromZero) / 10
    }

    /// Builds a window, or returns `nil` when the used percentage is missing
    /// or not a number. A missing value is dropped, never shown as 100% left.
    public static func make(
        id: String,
        label: String? = nil,
        minutes: Int?,
        usedPercent: JSONValue?,
        resetsAt: Date?,
        scope: String? = nil
    ) -> UsageWindow? {
        guard let raw = usedPercent?.numberValue else { return nil }
        let used = clampPercent(raw)
        return UsageWindow(
            id: id,
            label: label ?? Self.label(minutes: minutes),
            minutes: minutes,
            scope: scope.flatMap { $0.isEmpty ? nil : $0 },
            usedPercent: used,
            remainingPercent: remainingPercent(used: used),
            resetsAt: resetsAt
        )
    }

    /// Keeps the first window with each id.
    public static func deduplicated(_ windows: [UsageWindow]) -> [UsageWindow] {
        var seen = Set<String>()
        return windows.filter { seen.insert($0.id).inserted }
    }

    /// Unscoped windows first, then shortest first; a window of unknown length
    /// sorts last. Ties keep their input order.
    public static func sorted(_ windows: [UsageWindow]) -> [UsageWindow] {
        windows.enumerated().sorted { lhs, rhs in
            let lhsKey = sortKey(lhs.element), rhsKey = sortKey(rhs.element)
            if lhsKey.scoped != rhsKey.scoped { return !lhsKey.scoped }
            if lhsKey.minutes != rhsKey.minutes { return lhsKey.minutes < rhsKey.minutes }
            return lhs.offset < rhs.offset
        }.map(\.element)
    }

    /// `deduplicated` then `sorted`, as every normalizer finishes.
    public static func finish(_ windows: [UsageWindow]) -> [UsageWindow] {
        sorted(deduplicated(windows))
    }

    private static func sortKey(_ window: UsageWindow) -> (scoped: Bool, minutes: Int) {
        (window.scope.map { !$0.isEmpty } ?? false, window.minutes ?? Int.max)
    }
}

/// Converts the timestamps providers send.
public enum Timestamps {
    private static let withFraction = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
    private static let withoutFraction = Date.ISO8601FormatStyle()
    private static let dateOnly = Date.ISO8601FormatStyle().year().month().day()

    /// Unix seconds (a number, or a string holding one) to a date.
    public static func fromUnixSeconds(_ value: JSONValue?) -> Date? {
        guard let seconds = value?.numberValue else { return nil }
        return Date(timeIntervalSince1970: seconds)
    }

    /// An ISO 8601 timestamp, with or without fractional seconds, `Z` or an
    /// offset, or a bare date (UTC midnight). A number is read as Unix seconds.
    /// Anything else, including an empty string, gives `nil`.
    public static func fromISO8601(_ value: JSONValue?) -> Date? {
        switch value {
        case let .string(text)?:
            let trimmed = text.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { return nil }
            return (try? withFraction.parse(trimmed))
                ?? (try? withoutFraction.parse(trimmed))
                ?? (try? dateOnly.parse(trimmed))
        case let .number(seconds)? where seconds.isFinite && seconds != 0:
            return Date(timeIntervalSince1970: seconds)
        default:
            return nil
        }
    }

    /// ISO 8601 in UTC with milliseconds, as JavaScript's `toISOString()` writes it.
    public static func iso8601(_ date: Date) -> String {
        withFraction.format(date)
    }
}
