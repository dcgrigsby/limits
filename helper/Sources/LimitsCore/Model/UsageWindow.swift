import Foundation

/// One rate-limit window of one provider, such as Claude's 5-hour session or
/// Codex's weekly limit. Ported from the window objects that touchbar-layers'
/// `quota-core.mjs` builds in `makeWindow`.
public struct UsageWindow: Sendable, Hashable, Codable {
    /// Stable within a provider, for example `claude:five_hour` or `codex:10080`.
    public var id: String
    /// What the dashboard prints: `5h`, `7d`, or a scope plus a length, such as `Opus 7d`.
    public var label: String
    /// The window's length in minutes, when the provider says.
    public var minutes: Int?
    /// A model or product the limit applies to; `nil` for the account-wide limit.
    public var scope: String?
    /// Percent used, clamped to 0...100.
    public var usedPercent: Double
    /// Percent left, `100 - usedPercent` rounded to 0.1.
    public var remainingPercent: Double
    /// When the window resets, when the provider says.
    public var resetsAt: Date?

    public init(
        id: String,
        label: String,
        minutes: Int?,
        scope: String?,
        usedPercent: Double,
        remainingPercent: Double,
        resetsAt: Date?
    ) {
        self.id = id
        self.label = label
        self.minutes = minutes
        self.scope = scope
        self.usedPercent = usedPercent
        self.remainingPercent = remainingPercent
        self.resetsAt = resetsAt
    }
}
