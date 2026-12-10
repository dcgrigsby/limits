import CryptoKit
import Foundation

/// Clock times for the dashboard, in the user's locale and time zone.
///
/// Reset times are absolute clock times, not countdowns, so they stay right
/// on a screen that has not refreshed for hours: "3:20 PM" when the reset is
/// at most 24 hours away, "Thu 3:20 PM" beyond that. The hour cycle (12 or
/// 24 hours) and the weekday names come from the locale.
public struct ClockFormat: Sendable {
    public let locale: Locale
    public let timeZone: TimeZone

    public init(locale: Locale = .autoupdatingCurrent, timeZone: TimeZone = .autoupdatingCurrent) {
        self.locale = locale
        self.timeZone = timeZone
    }

    /// Hours and minutes only, such as `3:20 PM` or `15:20`.
    public func time(_ date: Date) -> String {
        Self.plainSpaces(formatter(template: "jmm").string(from: date))
    }

    /// Weekday, hours and minutes, such as `Thu 3:20 PM` or `Do., 15:20`.
    public func weekdayTime(_ date: Date) -> String {
        Self.plainSpaces(formatter(template: "EEEjmm").string(from: date))
    }

    /// A reset time seen from `now`: `time` when it is at most 24 hours
    /// ahead (or already past), `weekdayTime` beyond that.
    public func reset(_ date: Date, now: Date) -> String {
        date.timeIntervalSince(now) > 24 * 60 * 60 ? weekdayTime(date) : time(date)
    }

    /// ICU puts a narrow no-break space (U+202F) before AM/PM. Helvetica has
    /// no glyph for it, so the dashboard uses an ordinary space instead.
    static func plainSpaces(_ text: String) -> String {
        text.replacingOccurrences(of: "\u{202F}", with: " ").replacingOccurrences(of: "\u{00A0}", with: " ")
    }

    private func formatter(template: String) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.timeZone = timeZone
        formatter.calendar = locale.calendar
        formatter.dateFormat = DateFormatter.dateFormat(fromTemplate: template, options: 0, locale: locale)
        return formatter
    }
}

/// What the dashboard says, before any geometry: the header, and for each
/// provider its heading and one row per window. `DashboardLayout` places it
/// and `DashboardRenderer` draws it.
///
/// Markers follow `ProviderSummary`: `~` before a stale percentage, `—` for a
/// window whose reset time has passed, and `N/A` for a provider that has never
/// had data. A provider with no data is never drawn as 100% left.
public struct DashboardContent: Sendable, Hashable {
    public struct Row: Sendable, Hashable {
        public enum Kind: Sendable, Hashable {
            /// Current numbers.
            case fresh
            /// The provider's data is older than the stale limit.
            case stale
            /// The window's reset time has passed: its percentage no longer applies.
            case expired
            /// The provider has never had data.
            case noData
        }

        public var kind: Kind
        /// `5h`, `7d`, or a scoped label such as `Opus 7d`; empty for `noData`.
        public var label: String
        /// `80%`, `~80%`, `—` or `N/A`.
        public var percent: String
        /// How much of the bar to fill, 0...1; `nil` draws the outline only.
        public var fill: Double?
        /// The reset as a clock time, `—` when expired or unknown, or a short
        /// note for `noData`.
        public var reset: String

        public init(kind: Kind, label: String, percent: String, fill: Double?, reset: String) {
            self.kind = kind
            self.label = label
            self.percent = percent
            self.fill = fill
            self.reset = reset
        }
    }

    public struct Block: Sendable, Hashable {
        public var name: String
        /// The plan, capitalized, such as `Max` or `Plus`.
        public var plan: String?
        /// Right-aligned on the heading line: `~ as of 9:10 AM` when stale.
        public var note: String?
        public var rows: [Row]

        public init(name: String, plan: String?, note: String?, rows: [Row]) {
            self.name = name
            self.plan = plan
            self.note = note
            self.rows = rows
        }
    }

    public var title: String
    /// `Updated 10:41 AM`.
    public var updated: String
    public var blocks: [Block]

    public init(title: String = "Limits", updated: String, blocks: [Block]) {
        self.title = title
        self.updated = updated
        self.blocks = blocks
    }

    /// The content for a display state.
    public init(state: DisplayState, clock: ClockFormat = ClockFormat()) {
        let blocks = state.providers.map { provider in
            Self.block(for: provider, now: state.now, staleAfter: state.staleAfter, clock: clock)
        }
        self.init(updated: "Updated \(clock.time(state.now))", blocks: blocks)
    }

    static func block(
        for provider: DisplayState.Provider,
        now: Date,
        staleAfter: TimeInterval,
        clock: ClockFormat
    ) -> Block {
        let snapshot = provider.snapshot
        let plan = snapshot?.plan.flatMap { $0.isEmpty ? nil : $0.prefix(1).uppercased() + $0.dropFirst() }
        let windows = snapshot?.windows ?? []
        guard !windows.isEmpty else {
            let row = Row(kind: .noData, label: "", percent: "N/A", fill: nil, reset: "no data yet")
            return Block(name: provider.name, plan: plan, note: nil, rows: [row])
        }

        let stale = Staleness.state(of: snapshot, now: now, staleAfter: staleAfter).isStale
        var note: String?
        if stale {
            note = snapshot?.fetchedAt.map { "~ as of \(Self.asOf($0, now: now, clock: clock))" } ?? "~ stale"
        }

        let rows = windows.map { window -> Row in
            let percent = Int(window.remainingPercent.rounded(.toNearestOrAwayFromZero))
            if Staleness.isExpired(window, now: now) {
                return Row(kind: .expired, label: window.label, percent: "—", fill: nil, reset: "—")
            }
            let reset = window.resetsAt.map { clock.reset($0, now: now) } ?? "—"
            let fill = Windows.clampPercent(window.remainingPercent) / 100
            return Row(
                kind: stale ? .stale : .fresh,
                label: window.label,
                percent: stale ? "~\(percent)%" : "\(percent)%",
                fill: fill,
                reset: reset
            )
        }
        return Block(name: provider.name, plan: plan, note: note, rows: rows)
    }

    /// When stale data was fetched: the clock time if it was within the last
    /// 24 hours, otherwise with the weekday.
    static func asOf(_ fetchedAt: Date, now: Date, clock: ClockFormat) -> String {
        now.timeIntervalSince(fetchedAt) > 24 * 60 * 60 ? clock.weekdayTime(fetchedAt) : clock.time(fetchedAt)
    }

    /// A stable SHA-256, in lowercase hex, of everything the dashboard shows
    /// **except** the "Updated" clock, together with the size it is drawn at.
    /// The clock changes every minute; `PushPolicy` handles it with its own
    /// "more than 30 minutes behind" rule, so it must not count as a change of
    /// content. Bump `DashboardLayout.version` when the drawing changes so
    /// the hash changes with it.
    public func contentHash(width: Int, height: Int) -> String {
        var text = "limits-dashboard:v\(DashboardLayout.version):\(width)x\(height)\n"
        text += "title:\(title)\n"
        for block in blocks {
            text += "block:\(block.name)|\(block.plan ?? "")|\(block.note ?? "")\n"
            for row in block.rows {
                let fill = row.fill.map { String(format: "%.4f", $0) } ?? "-"
                text += "row:\(row.kind)|\(row.label)|\(row.percent)|\(fill)|\(row.reset)\n"
            }
        }
        return SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}
