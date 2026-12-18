import CryptoKit
import Foundation

/// Clock times, in the user's locale and time zone, for the menu (the
/// dashboard shows none).
///
/// Reset times are absolute clock times, not countdowns, so they stay right
/// after hours without a refresh: "3:20 PM" when the reset is at most 24
/// hours away, "Thu 3:20 PM" beyond that. The hour cycle (12 or 24 hours)
/// and the weekday names come from the locale.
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
    /// no glyph for it, so Limits uses an ordinary space instead.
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

/// What the dashboard says, before any geometry: for each provider one dial
/// per account-wide window it has, at most two. `DashboardLayout` places it
/// and `DashboardRenderer` draws it.
///
/// Every plan has an account-wide weekly window, and some also a 5-hour one
/// (December 2026: Claude Pro and Max 5h and 7d, Claude Ultra 7d only; Codex
/// Plus 5h and 7d, Codex Pro 7d only). So a provider shows `7d`, or `5h` then
/// `7d`, and with both providers on the screen has two to four dials. Scoped
/// windows (`Opus 7d`, `Spark 5h`) are not drawn; the menu still lists them.
///
/// Each dial shows percent **left**, like a fuel gauge: full at the right end
/// (`F`), empty at the left (`E`), where the low band (0-20% left) is. There
/// is no header, no clock, no reset time and no timestamp anywhere.
///
/// Markers, per dial:
/// - **stale**: Limits cannot update the dial. No needle and no number; a
///   black pill reading `stale` instead. A provider is stale when its latest
///   collection failed (its snapshot carries an error; a success clears it),
///   and every dial is stale on the screen pushed before the Mac sleeps or
///   Limits quits (`DisplayState.allStale`). Age alone never makes a dial
///   stale: an idle Claude Code is current, just quiet.
/// - **expired** (`—`, no needle): the window's reset time has passed and no
///   newer data came.
/// - **N/A** (no dial at all): the provider has never had data. A provider
///   with no data is never drawn as 0% or 100% left.
public struct DashboardContent: Sendable, Hashable {
    public struct Dial: Sendable, Hashable {
        public enum Kind: Sendable, Hashable {
            /// Current numbers.
            case fresh
            /// Limits cannot update this dial.
            case stale
            /// The window's reset time has passed: its percentage no longer applies.
            case expired
        }

        public var kind: Kind
        /// The time left to the reset (`2h`, `3d`), or the window's own
        /// label (`5h`, `7d`) when stale or expired.
        public var label: String
        /// Percent left: `58%`; `—` when expired; `stale` (drawn as a pill) when stale.
        public var percent: String
        /// Where the needle points, 0...1 of the sweep (fraction left);
        /// `nil` draws no needle.
        public var left: Double?

        public init(kind: Kind, label: String, percent: String, left: Double?) {
            self.kind = kind
            self.label = label
            self.percent = percent
            self.left = left
        }
    }

    public struct Provider: Sendable, Hashable {
        /// Picks the logo: `claude`, `codex`.
        public var id: String
        /// Shown in place of the logo when there is none.
        public var name: String
        /// `5h` then `7d`, each when the provider has it; empty when the
        /// provider has never had data.
        public var dials: [Dial]

        /// What a provider without data shows in place of dials.
        public static let noData = "N/A"

        public init(id: String, name: String, dials: [Dial]) {
            self.id = id
            self.name = name
            self.dials = dials
        }
    }

    /// The text in a stale dial's pill.
    public static let staleText = "stale"

    public var providers: [Provider]

    public init(providers: [Provider]) {
        self.providers = providers
    }

    /// The content for a display state.
    public init(state: DisplayState) {
        self.init(providers: state.providers.map {
            Self.provider($0, now: state.now, allStale: state.allStale)
        })
    }

    static func provider(_ provider: DisplayState.Provider, now: Date, allStale: Bool) -> Provider {
        let snapshot = provider.snapshot
        let windows = shownWindows(snapshot?.windows ?? [])
        guard !windows.isEmpty else { return Provider(id: provider.id, name: provider.name, dials: []) }

        let stale = allStale || isStale(snapshot)
        let dials = windows.map { window -> Dial in
            if stale {
                return Dial(kind: .stale, label: window.label, percent: staleText, left: nil)
            }
            if Staleness.isExpired(window, now: now) {
                return Dial(kind: .expired, label: window.label, percent: "—", left: nil)
            }
            let left = Windows.clampPercent(window.remainingPercent)
            return Dial(kind: .fresh, label: countdown(window, now: now),
                        percent: "\(Int(left.rounded(.toNearestOrAwayFromZero)))%", left: left / 100)
        }
        return Provider(id: provider.id, name: provider.name, dials: dials)
    }

    /// The lengths of the windows the dashboard draws, in minutes, in order:
    /// 5 hours, then 7 days.
    public static let shownMinutes = [300, 10080]

    /// The account-wide 5-hour and 7-day windows, in that order, each when
    /// present (the first of each, should there be two). Scoped windows and
    /// windows of other lengths are left out. A provider whose data has
    /// neither shows `N/A`, as one without data does.
    public static func shownWindows(_ windows: [UsageWindow]) -> [UsageWindow] {
        shownMinutes.compactMap { minutes in
            windows.first { $0.minutes == minutes && ($0.scope ?? "").isEmpty }
        }
    }

    /// The time left until a window resets, rounded down so it never
    /// overstates it: whole days (`6d`), then hours on the last day (`14h`),
    /// then `<1h`. A scoped window keeps its scope (`Opus 6d`). Without a reset
    /// time, the window's own label (`7d`). Stale and expired dials keep the
    /// window's label, since a countdown on a screen that is not updating
    /// would drift.
    public static func countdown(_ window: UsageWindow, now: Date) -> String {
        guard let resetsAt = window.resetsAt else { return window.label }
        let seconds = max(0, resetsAt.timeIntervalSince(now))
        let text: String
        if seconds >= 86_400 {
            text = "\(Int(seconds / 86_400))d"
        } else if seconds >= 3_600 {
            text = "\(Int(seconds / 3_600))h"
        } else {
            text = "<1h"
        }
        guard let scope = window.scope, !scope.isEmpty else { return text }
        return "\(scope) \(text)"
    }

    /// Whether the provider's latest collection failed: the store keeps the
    /// last windows and records the error, and the next success clears it.
    public static func isStale(_ snapshot: ProviderSnapshot?) -> Bool {
        snapshot?.error != nil
    }

    /// A stable SHA-256, in lowercase hex, of everything the dashboard shows,
    /// together with the size it is drawn at. Nothing on the screen depends
    /// on the clock except the countdown labels, which change at most once an
    /// hour. Stale dials are content, so the all-stale screen is never
    /// taken for a duplicate of the screen it replaces. Bump
    /// `DashboardLayout.version` when the drawing changes so the hash changes
    /// with it.
    public func contentHash(width: Int, height: Int) -> String {
        var text = "limits-dashboard:v\(DashboardLayout.version):\(width)x\(height)\n"
        for provider in providers {
            text += "provider:\(provider.id)|\(provider.name)|\(provider.dials.count)\n"
            for dial in provider.dials {
                let left = dial.left.map { String(format: "%.4f", $0) } ?? "-"
                text += "dial:\(dial.kind)|\(dial.label)|\(dial.percent)|\(left)\n"
            }
        }
        return SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}
