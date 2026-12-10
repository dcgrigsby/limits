import Foundation

/// How much of a limit is left, as touchbar-layers colours it. The e-paper
/// dashboard is 1-bit, so renderers map these states to marks rather than
/// colours; the names follow the reference for traceability.
public enum ColorState: String, Sendable, Hashable, Codable, CaseIterable {
    /// More than 60% left.
    case green
    /// 30% to 60% left.
    case yellow
    /// 10% to just under 30% left.
    case orange
    /// Under 10% left.
    case red
    /// Stale or unknown.
    case grey

    /// The state for a remaining percentage; `nil` or not finite is `grey`.
    public init(remainingPercent: Double?) {
        guard let remaining = remainingPercent, remaining.isFinite else {
            self = .grey
            return
        }
        if remaining > 60 {
            self = .green
        } else if remaining >= 30 {
            self = .yellow
        } else if remaining >= 10 {
            self = .orange
        } else {
            self = .red
        }
    }
}

/// Compact time-until-reset text from touchbar-layers' `formatDuration`:
/// `45m`, `3h05`, `2h`, `2d3h`, `2d`; rounded up to the minute; `0m` once
/// due; `—` when unknown.
public enum DurationFormat {
    public static func compact(_ interval: TimeInterval?) -> String {
        guard let interval, interval.isFinite else { return "—" }
        if interval <= 0 { return "0m" }
        let totalMinutes = Int((interval / 60).rounded(.up))
        let days = totalMinutes / 1440
        let hours = (totalMinutes % 1440) / 60
        let minutes = totalMinutes % 60
        if days > 0 { return hours > 0 ? "\(days)d\(hours)h" : "\(days)d" }
        if hours > 0 { return minutes > 0 ? "\(hours)h\(String(format: "%02d", minutes))" : "\(hours)h" }
        return "\(minutes)m"
    }
}
