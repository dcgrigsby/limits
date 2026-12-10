import Foundation

/// A one-line text summary of a provider and its overall colour state.
/// Ported from `renderTile` in touchbar-layers' `quota-core.mjs`, without the
/// Touch Bar colours. `limits-cli` can print it; the dashboard renderer uses
/// the same rules for `~` (stale), `—` (expired) and `N/A` (no data).
public struct ProviderSummary: Sendable, Hashable {
    /// For example `Codex  5h 80% 2h  7d 15% 3d`, or `Claude N/A`.
    public var text: String
    /// The state of the window with the least left, ignoring expired windows;
    /// `grey` when the provider is stale.
    public var color: ColorState

    public init(text: String, color: ColorState) {
        self.text = text
        self.color = color
    }

    public init(
        name: String,
        snapshot: ProviderSnapshot?,
        now: Date,
        staleAfter: TimeInterval = Staleness.defaultStaleAfter
    ) {
        let windows = snapshot?.windows ?? []
        guard !windows.isEmpty else {
            self.init(text: "\(name) N/A", color: .grey)
            return
        }
        let stale = Staleness.state(of: snapshot, now: now, staleAfter: staleAfter).isStale
        var worst: Double?
        let parts = windows.map { window -> String in
            let expired = Staleness.isExpired(window, now: now)
            let mark = stale || expired ? "~" : ""
            let reset = expired ? "—" : DurationFormat.compact(Staleness.timeToReset(window, now: now))
            if !expired, worst.map({ window.remainingPercent < $0 }) ?? true {
                worst = window.remainingPercent
            }
            let percent = Int(window.remainingPercent.rounded(.toNearestOrAwayFromZero))
            return "\(window.label) \(mark)\(percent)% \(reset)"
        }
        self.init(
            text: "\(name)  \(parts.joined(separator: "  "))",
            color: stale ? .grey : ColorState(remainingPercent: worst)
        )
    }
}
