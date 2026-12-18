import Foundation
import Testing
@testable import LimitsCore

/// Fixed inputs for the dashboard tests: Thursday 2026-12-10 10:41 AM in
/// Chicago, formatted with `en_US_POSIX` so the snapshots do not depend on
/// the Mac's settings.
enum DashboardFixtures {
    static let now = Date(timeIntervalSince1970: 1_796_920_860) // 2026-12-10T16:41:00Z
    static let chicago = TimeZone(identifier: "America/Chicago")!
    static let clock = ClockFormat(locale: Locale(identifier: "en_US_POSIX"), timeZone: chicago)

    static func window(
        _ label: String, minutes: Int?, used: Double, resetsIn: TimeInterval?, scope: String? = nil
    ) -> UsageWindow {
        UsageWindow(
            id: "\(scope ?? "all"):\(minutes ?? 0)",
            label: label,
            minutes: minutes,
            scope: scope,
            usedPercent: used,
            remainingPercent: 100 - used,
            resetsAt: resetsIn.map { now.addingTimeInterval($0) }
        )
    }

    static let hour: TimeInterval = 3600

    /// Claude 5h 58% left (42% used), 7d 82%: the numbers of the approved design.
    /// Without `fiveHour`, the 7d window only (Claude Ultra).
    static func claude(
        fetchedAgo: TimeInterval = 120, fiveHourResetsIn: TimeInterval = 2 * hour + 39 * 60, fiveHour: Bool = true
    ) -> ProviderSnapshot {
        ProviderSnapshot(
            windows: (fiveHour ? [window("5h", minutes: 300, used: 42, resetsIn: fiveHourResetsIn)] : [])
                + [window("7d", minutes: 10080, used: 18, resetsIn: 4 * 24 * hour - 101 * 60)],
            plan: fiveHour ? "max" : "ultra",
            fetchedAt: now.addingTimeInterval(-fetchedAgo),
            source: "claude-statusline"
        )
    }

    /// Codex 7d 35% left (65% used); with `fiveHour`, a 5h window at 92% left too.
    static func codex(fetchedAgo: TimeInterval = 60, fiveHour: Bool = false) -> ProviderSnapshot {
        ProviderSnapshot(
            windows: (fiveHour ? [window("5h", minutes: 300, used: 8, resetsIn: 4 * hour + 19 * 60)] : [])
                + [window("7d", minutes: 10080, used: 65, resetsIn: 3 * 24 * hour + 5 * hour)],
            plan: "plus",
            fetchedAt: now.addingTimeInterval(-fetchedAgo),
            source: "codex-app-server"
        )
    }

    static func state(claude: ProviderSnapshot?, codex: ProviderSnapshot?) -> DisplayState {
        DisplayState(
            providers: [
                .init(id: "claude", name: "Claude", snapshot: claude),
                .init(id: "codex", name: "Codex", snapshot: codex),
            ],
            now: now
        )
    }

    /// Only some providers enabled: the others are not in the state at all.
    static func only(_ id: String, _ snapshot: ProviderSnapshot?) -> DisplayState {
        DisplayState(providers: [.init(id: id, name: id == "claude" ? "Claude" : "Codex", snapshot: snapshot)],
                     now: now)
    }

    /// The snapshot states. Every plan has a 7d window and some a 5h one, so
    /// with both providers there are four combinations: `two`, `fresh`,
    /// `three` and `four`.
    static let states: [String: DisplayState] = [
        // Weekly-only plans on both sides (Claude Ultra, Codex Pro): two dials.
        "two": state(claude: claude(fiveHour: false), codex: codex()),
        // The approved design: Claude 5h and 7d (Pro, Max), Codex 7d (Pro).
        "fresh": state(claude: claude(), codex: codex()),
        // Claude 7d (Ultra), Codex 5h and 7d (Plus): three dials.
        "three": state(claude: claude(fiveHour: false), codex: codex(fiveHour: true)),
        // Both with a 5h window (Claude Pro or Max, Codex Plus): four dials.
        "four": state(claude: claude(), codex: codex(fiveHour: true)),
        // Only Codex enabled: one dial.
        "one": only("codex", codex()),
        // Codex's latest collection failed (app-server unreachable); Claude
        // Code has been idle for three hours, which is not stale.
        "stale": state(claude: claude(fetchedAgo: 3 * hour, fiveHourResetsIn: 4 * hour),
                       codex: codex().merging(failure: "app_server_unavailable", at: now)),
        // The screen pushed before sleep and quit.
        "allStale": state(claude: claude(), codex: codex()).markingAllStale(),
        // Claude's 5-hour window reset 20 minutes ago.
        "expired": state(claude: claude(fiveHourResetsIn: -20 * 60), codex: codex()),
        // Claude has never been collected; Codex failed before its first success.
        "na": state(claude: nil, codex: ProviderSnapshot(error: "network", errorAt: now)),
    ]

    /// Landscape and portrait, at both panel sizes.
    static let sizes = [(400, 300), (800, 480), (300, 400), (480, 800)]
}

@Suite("Render: clock times")
struct RenderClockTests {
    let now = DashboardFixtures.now

    @Test("Within 24 hours a reset is a clock time; beyond, it adds the weekday")
    func resetFormat() {
        let clock = DashboardFixtures.clock
        #expect(clock.time(now) == "10:41 AM")
        #expect(clock.reset(now.addingTimeInterval(2 * 3600 + 39 * 60), now: now) == "1:20 PM")
        #expect(clock.reset(now.addingTimeInterval(24 * 3600), now: now) == "10:41 AM")
        #expect(clock.reset(now.addingTimeInterval(24 * 3600 + 60), now: now) == "Fri 10:42 AM")
        #expect(clock.reset(now.addingTimeInterval(4 * 24 * 3600 - 101 * 60), now: now) == "Mon 9:00 AM")
    }

    @Test("Clock times follow the locale's hour cycle and weekday names")
    func locales() {
        let reset = now.addingTimeInterval(3 * 24 * 3600 + 5 * 3600) // Sunday 3:41 PM in Chicago
        let us = ClockFormat(locale: Locale(identifier: "en_US"), timeZone: DashboardFixtures.chicago)
        // ICU's narrow no-break space before PM becomes an ordinary space.
        #expect(us.reset(reset, now: now) == "Sun 3:41 PM")

        let gb = ClockFormat(locale: Locale(identifier: "en_GB"), timeZone: DashboardFixtures.chicago)
        #expect(gb.time(reset) == "15:41")
        #expect(gb.reset(reset, now: now).contains("Sun"))

        let de = ClockFormat(locale: Locale(identifier: "de_DE"), timeZone: DashboardFixtures.chicago)
        #expect(de.time(reset) == "15:41")
        #expect(de.reset(reset, now: now).hasPrefix("So"))
    }

    @Test("Clock times follow the time zone")
    func timeZones() {
        let posix = Locale(identifier: "en_US_POSIX")
        #expect(ClockFormat(locale: posix, timeZone: TimeZone(identifier: "UTC")!).time(now) == "4:41 PM")
        #expect(ClockFormat(locale: posix, timeZone: TimeZone(identifier: "Asia/Tokyo")!).time(now) == "1:41 AM")
        // Thursday in Chicago is already Friday in Tokyo.
        let tokyo = ClockFormat(locale: posix, timeZone: TimeZone(identifier: "Asia/Tokyo")!)
        #expect(tokyo.reset(now.addingTimeInterval(2 * 24 * 3600), now: now) == "Sun 1:41 AM")
    }
}

@Suite("Render: dashboard content")
struct RenderContentTests {
    typealias F = DashboardFixtures

    func content(_ name: String) -> DashboardContent {
        DashboardContent(state: F.states[name]!)
    }

    @Test("Only the account-wide 5h and 7d windows are drawn, 5h first; scoped and other windows are not")
    func shownWindows() {
        let state = F.only("claude", ProviderSnapshot(
            windows: [
                F.window("Opus 7d", minutes: 10080, used: 88, resetsIn: 4 * 24 * F.hour, scope: "Opus"),
                F.window("Spark 5h", minutes: 300, used: 0, resetsIn: 5 * F.hour, scope: "Spark"),
                F.window("7d", minutes: 10080, used: 19, resetsIn: 4 * 24 * F.hour),
                F.window("1d", minutes: 1440, used: 50, resetsIn: 20 * F.hour),
                F.window("?", minutes: nil, used: 50, resetsIn: F.hour),
                F.window("5h", minutes: 300, used: 36, resetsIn: 2 * F.hour),
                F.window("5h", minutes: 300, used: 99, resetsIn: 3 * F.hour),
            ],
            fetchedAt: F.now))
        let dials = DashboardContent(state: state).providers[0].dials
        #expect(dials.map(\.label) == ["2h", "4d"])
        #expect(dials.map(\.percent) == ["64%", "81%"])
        #expect(DashboardContent.shownMinutes == [300, 10080])

        // An empty scope counts as account-wide.
        let empty = F.window("7d", minutes: 10080, used: 10, resetsIn: F.hour, scope: "")
        #expect(DashboardContent.shownWindows([empty]) == [empty])

        // Only scoped windows: nothing to draw, so N/A.
        let scoped = F.only("codex", ProviderSnapshot(
            windows: [F.window("Spark 7d", minutes: 10080, used: 10, resetsIn: F.hour, scope: "Spark")],
            fetchedAt: F.now))
        #expect(DashboardContent(state: scoped).providers[0].dials.isEmpty)
    }

    @Test("Countdown: whole days, then hours, then <1h, rounded down; scope kept; no reset time keeps the label")
    func countdown() {
        func label(_ resetsIn: TimeInterval?, scope: String? = nil) -> String {
            DashboardContent.countdown(F.window("7d", minutes: 10080, used: 10, resetsIn: resetsIn, scope: scope), now: F.now)
        }
        #expect(label(6 * 24 * F.hour + 23 * F.hour) == "6d")
        #expect(label(24 * F.hour) == "1d")
        #expect(label(24 * F.hour - 1) == "23h")
        #expect(label(F.hour) == "1h")
        #expect(label(59 * 60) == "<1h")
        #expect(label(-60) == "<1h")
        #expect(label(nil) == "7d")
        #expect(label(6 * 24 * F.hour, scope: "Opus") == "Opus 6d")
    }

    @Test("Stale and expired dials keep the window's own label, not a countdown")
    func staleLabels() {
        #expect(content("allStale").providers[0].dials.map(\.label) == ["5h", "7d"])
    }

    @Test("Fresh data: one dial per window showing percent left, no markers")
    func fresh() {
        let content = content("fresh")
        #expect(content.providers.map(\.name) == ["Claude", "Codex"])
        #expect(content.providers.map(\.id) == ["claude", "codex"])
        let claude = content.providers[0]
        #expect(claude.dials.map(\.label) == ["2h", "3d"]) // time left to reset, rounded down
        #expect(claude.dials.map(\.percent) == ["58%", "82%"])
        #expect(claude.dials.map(\.left) == [0.58, 0.82])
        #expect(content.providers[1].dials.map(\.percent) == ["35%"])
        #expect(content.providers.flatMap(\.dials).allSatisfy { $0.kind == .fresh })
        #expect(DashboardContent(state: F.states["four"]!).providers[1].dials.map(\.label) == ["4h", "3d"])
        #expect(DashboardContent(state: F.states["two"]!).providers.map { $0.dials.map(\.label) } == [["3d"], ["3d"]])
        #expect(DashboardContent(state: F.states["three"]!).providers.map { $0.dials.map(\.percent) }
            == [["82%"], ["92%", "35%"]])
    }

    @Test("Stale only when the latest collection failed, never by age")
    func stale() {
        let stale = content("stale")
        // Claude Code idle for hours: still its numbers.
        #expect(stale.providers[0].dials.map(\.percent) == ["58%", "82%"])
        #expect(stale.providers[0].dials.allSatisfy { $0.kind == .fresh })
        // Codex failed: no number, no needle, the stale pill.
        let codex = stale.providers[1].dials[0]
        #expect(codex.kind == .stale && codex.percent == "stale" && codex.left == nil)
        #expect(DashboardContent.staleText == "stale")

        // Days old and no error: still not stale.
        let old = DashboardContent(state: F.state(claude: F.claude(fetchedAgo: 3 * 24 * F.hour,
                                                                    fiveHourResetsIn: F.hour), codex: nil))
        #expect(old.providers[0].dials.allSatisfy { $0.kind == .fresh })

        // A success after the failure clears it.
        let failed = F.codex().merging(failure: "network", at: F.now)
        let recovered = failed.merging(success: NormalizedUsage(windows: failed.windows, plan: failed.plan),
                                       fetchedAt: F.now, source: nil)
        #expect(DashboardContent.isStale(failed) && !DashboardContent.isStale(recovered))
    }

    @Test("All stale: every dial with data is stale, N/A stays N/A")
    func allStale() {
        let content = content("allStale")
        #expect(content.providers.flatMap(\.dials).count == 3)
        #expect(content.providers.flatMap(\.dials).allSatisfy { $0.kind == .stale && $0.left == nil })
        let na = DashboardContent(state: F.states["na"]!.markingAllStale())
        #expect(na.providers.allSatisfy { $0.dials.isEmpty })
        // An expired window is stale too when Limits cannot update it.
        let expired = DashboardContent(state: F.states["expired"]!.markingAllStale())
        #expect(expired.providers[0].dials[0].kind == .stale)
    }

    @Test("Expired window: — and no needle")
    func expired() {
        let dial = content("expired").providers[0].dials[0]
        #expect(dial.kind == .expired)
        #expect(dial.percent == "—" && dial.left == nil)
        #expect(content("expired").providers[0].dials[1].kind == .fresh)
    }

    @Test("Never had data: no dials, never 0% or 100%")
    func noData() {
        for provider in content("na").providers {
            #expect(provider.dials.isEmpty)
        }
        #expect(DashboardContent.Provider.noData == "N/A")
    }

    @Test("The content hash follows the clock only through the countdowns; stale dials are content")
    func contentHash() {
        let state = F.states["fresh"]!
        var later = state
        later.now = state.now.addingTimeInterval(20 * 60) // every countdown keeps its unit: 2h, 3d, 3d
        let a = DashboardContent(state: state)
        #expect(a.contentHash(width: 400, height: 300) == DashboardContent(state: later).contentHash(width: 400, height: 300))
        var nextHour = state
        nextHour.now = state.now.addingTimeInterval(40 * 60) // Claude's 5h countdown drops from 2h to 1h
        #expect(a.contentHash(width: 400, height: 300) != DashboardContent(state: nextHour).contentHash(width: 400, height: 300))
        #expect(a.contentHash(width: 400, height: 300) == content("fresh").contentHash(width: 400, height: 300))

        // The all-stale screen is never a duplicate of the screen it replaces.
        #expect(content("allStale").contentHash(width: 400, height: 300) != a.contentHash(width: 400, height: 300))
        #expect(content("stale").contentHash(width: 400, height: 300) != a.contentHash(width: 400, height: 300))

        #expect(a.contentHash(width: 400, height: 300) != a.contentHash(width: 800, height: 480))
        var changed = state
        changed.providers[1].snapshot!.windows[0].remainingPercent = 34
        #expect(DashboardContent(state: changed).contentHash(width: 400, height: 300)
            != a.contentHash(width: 400, height: 300))
        #expect(a.contentHash(width: 400, height: 300).count == 64)
    }
}

@Suite("Render: layout and drawing")
struct RenderLayoutTests {
    typealias F = DashboardFixtures

    static let allSizes = DashboardFixtures.sizes

    func layout(_ name: String, _ width: Int = 400, _ height: Int = 300) -> DashboardLayout {
        DashboardLayout(content: DashboardContent(state: F.states[name]!), width: width, height: height)
    }

    @Test("Scale: 1 at 400×300, 1.6 at 800×480, the same in portrait")
    func scale() {
        #expect(DashboardLayout.scale(width: 400, height: 300) == 1)
        #expect(DashboardLayout.scale(width: 300, height: 400) == 1)
        #expect(DashboardLayout.scale(width: 800, height: 480) == 1.6)
        #expect(DashboardLayout.scale(width: 480, height: 800) == 1.6)
    }

    @Test("The needle sweeps 240° like a fuel gauge: empty at the lower left, full at the lower right")
    func needleAngle() throws {
        #expect(DashboardLayout.angle(left: 0) == 150)
        #expect(abs(DashboardLayout.angle(left: 0.42) - 250.8) < 1e-9)
        #expect(DashboardLayout.angle(left: 1) == 390)
        #expect(DashboardLayout.angle(left: 1.2) == 390 && DashboardLayout.angle(left: -0.1) == 150)

        // 0%, 42% and 100% left.
        let state = F.state(
            claude: ProviderSnapshot(
                windows: [
                    F.window("5h", minutes: 300, used: 100, resetsIn: F.hour),
                    F.window("7d", minutes: 10080, used: 58, resetsIn: F.hour),
                ],
                fetchedAt: F.now),
            codex: ProviderSnapshot(windows: [F.window("7d", minutes: 10080, used: 0, resetsIn: F.hour)],
                                    fetchedAt: F.now))
        for (width, height) in Self.allSizes {
            let dials = DashboardLayout(content: DashboardContent(state: state),
                                        width: width, height: height).dials
            #expect(dials.map(\.needleAngle) == [150, DashboardLayout.angle(left: 0.42), 390])
            let tips = try dials.map { try #require($0.needleTip) }
            // Empty: lower left. 42% left: up and a little left. Full: lower right.
            #expect(tips[0].x < dials[0].center.x && tips[0].y > dials[0].center.y)
            #expect(tips[1].x < dials[1].center.x && tips[1].y < dials[1].center.y - dials[1].radius / 2)
            #expect(dials[1].center.x - tips[1].x < dials[1].radius / 3)
            #expect(tips[2].x > dials[2].center.x && tips[2].y > dials[2].center.y)
            #expect(abs((tips[0].y - dials[0].center.y) - (tips[2].y - dials[2].center.y)) < 0.001)
        }
    }

    @Test("A dial and a logo per window, a group per enabled provider", arguments: allSizes)
    func dialCount(size: (width: Int, height: Int)) {
        let counts = ["two": [1, 1], "fresh": [2, 1], "three": [1, 2], "four": [2, 2], "one": [1], "stale": [2, 1], "allStale": [2, 1], "expired": [2, 1],
                      "na": [0, 0]]
        for (name, perGroup) in counts {
            let layout = layout(name, size.width, size.height)
            #expect(layout.groups.count == perGroup.count, "\(name)")
            #expect(layout.dials.count == perGroup.reduce(0, +), "\(name)")
            for (index, count) in perGroup.enumerated() {
                #expect(layout.dials.filter { $0.group == index }.count == count, "\(name) group \(index)")
            }
            // One logo under every dial, and one for a provider without data.
            #expect(layout.logos.count == perGroup.map { max(1, $0) }.reduce(0, +), "\(name)")
        }
        let fresh = layout("fresh", size.width, size.height)
        #expect(fresh.logos.map(\.provider) == ["claude", "claude", "codex"])
        // No frames, header, names or times: only dials, numbers and logos.
        #expect(Set(fresh.texts.map(\.string)) == ["58%", "82%", "35%", "2h", "3d", "E", "F"])
        #expect(fresh.shapes.allSatisfy { $0.ink == .black })
        // Each logo sits centred under its dial, below the percentage.
        for (dial, logo) in zip(fresh.dials, fresh.logos) {
            #expect(abs(Double(logo.rect.x) + Double(logo.rect.width) / 2 - dial.center.x) <= 1)
            #expect(Double(logo.rect.y) > dial.center.y + dial.radius / 2)
        }
    }

    @Test("Logos are 40 px at 400×300 and scale with the screen")
    func logoSize() {
        #expect(layout("fresh").logos.allSatisfy { $0.rect.width == 40 && $0.rect.height == 40 })
        #expect(layout("fresh", 800, 480).logos.allSatisfy { $0.rect.width == 64 })
        #expect(ProviderLogo.image(for: "claude") != nil && ProviderLogo.image(for: "codex") != nil)
        #expect(ProviderLogo.image(for: "other") == nil)
    }

    @Test("A provider without a logo shows its name in its place")
    func noLogo() {
        let state = DisplayState(providers: [.init(id: "gemini", name: "Gemini", snapshot: F.codex())], now: F.now)
        let layout = DashboardLayout(content: DashboardContent(state: state), width: 400, height: 300)
        #expect(layout.logos.isEmpty)
        #expect(layout.texts.contains { $0.string == "Gemini" })
    }

    @Test("E and F at the ends of every dial, level with the window label", arguments: allSizes)
    func endLetters(size: (width: Int, height: Int)) {
        for name in ["fresh", "allStale"] {
            let layout = layout(name, size.width, size.height)
            for dial in layout.dials {
                let near = layout.texts.filter {
                    abs(Double($0.baseline) - dial.center.y) < dial.radius
                        && abs(Double($0.x) + Double($0.width) / 2 - dial.center.x) < dial.radius
                }
                let e = near.filter { $0.string == "E" && Double($0.x + $0.width) < dial.center.x }
                let f = near.filter { $0.string == "F" && Double($0.x) > dial.center.x }
                #expect(e.count == 1 && f.count == 1, "\(name) \(size)")
                guard let label = near.first(where: { $0.string == dial.label }), let e = e.first, let f = f.first
                else { continue }
                #expect(abs(e.baseline - label.baseline) <= Int(dial.radius * 0.15) && e.baseline == f.baseline)
                // Inside the arc, clear of the label.
                #expect(Double(e.x) > dial.center.x - dial.radius && Double(f.x + f.width) < dial.center.x + dial.radius)
                #expect(e.x + e.width < label.x && label.x + label.width < f.x, "\(name) \(size): \(dial.label)")
            }
        }
    }

    @Test("Stale dials: no needle, no number, a black pill reading stale", arguments: allSizes)
    func stalePill(size: (width: Int, height: Int)) {
        let stale = layout("stale", size.width, size.height)
        #expect(stale.dials.map { $0.needleAngle != nil } == [true, true, false])
        #expect(stale.pills.count == 1)
        #expect(stale.texts.filter { $0.ink == .white }.map(\.string) == ["stale"])
        #expect(!stale.texts.contains { $0.string == "35%" })
        #expect(stale.texts.contains { $0.string == "58%" } && stale.texts.contains { $0.string == "82%" })
        // The pill sits under its dial, where the number would be, and holds its text.
        let pill = stale.pills[0], dial = stale.dials[2]
        #expect(abs(Double(pill.x) + Double(pill.width) / 2 - dial.center.x) <= 1)
        #expect(Double(pill.y) > dial.center.y + dial.radius / 2 && pill.maxY < stale.logos[2].rect.y)
        let text = stale.texts.first { $0.ink == .white }!
        #expect(text.x >= pill.x && text.x + text.width <= pill.maxX && text.baseline <= pill.maxY
            && text.baseline - DashboardLayout.capHeight(text.font) >= pill.y)
        // In landscape the fresh numbers share the row and sit level with the pill.
        if size.width > size.height {
            let number = stale.texts.first { $0.string == "58%" }!
            let numberMiddle = Double(number.baseline) - Double(DashboardLayout.capHeight(number.font)) / 2
            #expect(abs(numberMiddle - (Double(pill.y) + Double(pill.height) / 2)) <= 1.5)
        }

        let all = layout("allStale", size.width, size.height)
        #expect(all.dials.count == 3 && all.dials.allSatisfy { $0.needleAngle == nil && $0.needleTip == nil })
        #expect(all.pills.count == 3)
        #expect(!all.texts.contains { $0.string.hasSuffix("%") })
        #expect(all.logos.map(\.provider) == ["claude", "claude", "codex"])
    }

    @Test("N/A and the expired marker", arguments: allSizes)
    func markers(size: (width: Int, height: Int)) {
        let fresh = layout("fresh", size.width, size.height)
        #expect(fresh.dials.allSatisfy { $0.needleAngle != nil })
        #expect(fresh.pills.isEmpty)

        let expired = layout("expired", size.width, size.height)
        #expect(expired.dials[0].needleAngle == nil && expired.dials[0].needleTip == nil)
        #expect(expired.texts.contains { $0.string == "—" })
        #expect(expired.dials[1].needleAngle != nil)
        #expect(expired.pills.isEmpty)

        let na = layout("na", size.width, size.height)
        #expect(na.dials.isEmpty && na.pills.isEmpty)
        #expect(na.texts.filter { $0.string == "N/A" }.count == 2)
        #expect(!na.texts.contains { $0.string.hasSuffix("%") })
        #expect(na.logos.map(\.provider) == ["claude", "codex"])
    }

    @Test("Landscape puts the providers side by side, portrait stacks them")
    func orientation() {
        for (width, height) in [(400, 300), (800, 480)] {
            let groups = layout("fresh", width, height).groups
            #expect(groups[0].frame.maxX <= groups[1].frame.x && groups[0].frame.y == groups[1].frame.y)
            // A column per dial: Claude's two take twice Codex's one.
            #expect(abs(Double(groups[0].frame.width) / Double(groups[1].frame.width) - 2) < 0.05)
        }
        for (width, height) in [(300, 400), (480, 800)] {
            let layout = layout("four", width, height)
            let groups = layout.groups
            #expect(groups[0].frame.maxY <= groups[1].frame.y && groups[0].frame.x == groups[1].frame.x)
            // Dials still sit in a row inside each provider.
            for group in 0..<2 {
                let dials = layout.dials.filter { $0.group == group }
                #expect(dials.count == 2 && dials[0].center.y == dials[1].center.y && dials[0].center.x < dials[1].center.x)
                #expect(dials.allSatisfy { $0.center.y > Double(groups[group].frame.y)
                    && $0.center.y < Double(groups[group].frame.maxY) })
            }
        }
    }

    @Test("Everything stays inside the canvas, and dials inside their provider's part", arguments: allSizes)
    func inBounds(size: (width: Int, height: Int)) {
        for (name, state) in F.states {
            let layout = DashboardLayout(
                content: DashboardContent(state: state), width: size.width, height: size.height
            )
            for text in layout.texts {
                #expect(text.x >= 0 && text.x + text.width <= size.width, "\(name) \(size): \(text.string)")
                #expect(text.baseline > 0 && text.baseline < size.height, "\(name) \(size): \(text.string)")
            }
            for point in layout.shapes.flatMap(\.paths).joined() {
                #expect(point.x >= 0 && point.x <= Double(size.width) && point.y >= 0 && point.y <= Double(size.height),
                        "\(name) \(size): \(point)")
            }
            for logo in layout.logos {
                #expect(logo.rect.x >= 0 && logo.rect.maxX <= size.width && logo.rect.y >= 0
                    && logo.rect.maxY <= size.height, "\(name) \(size): \(logo)")
            }
            for dial in layout.dials {
                let frame = layout.groups[dial.group].frame
                #expect(dial.center.x - dial.radius >= Double(frame.x)
                    && dial.center.x + dial.radius <= Double(frame.maxX)
                    && dial.center.y - dial.radius >= Double(frame.y)
                    && dial.center.y + dial.radius / 2 <= Double(frame.maxY), "\(name) \(size): \(dial.label)")
            }
        }
    }

    @Test("Labels, percentages, pills and logos do not overlap", arguments: allSizes)
    func noOverlap(size: (width: Int, height: Int)) {
        for (name, state) in F.states {
            let layout = DashboardLayout(
                content: DashboardContent(state: state), width: size.width, height: size.height)
            // White text sits inside its pill (checked in stalePill); the pill stands for both.
            let boxes = layout.texts.filter { $0.ink == .black }.map { text -> (String, Int, Int, Int, Int) in
                let cap = DashboardLayout.capHeight(text.font)
                return (text.string, text.x, text.baseline - cap, text.x + text.width, text.baseline)
            } + layout.logos.map { ("logo", $0.rect.x, $0.rect.y, $0.rect.maxX, $0.rect.maxY) }
                + layout.pills.map { ("pill", $0.x, $0.y, $0.maxX, $0.maxY) }
            for (i, a) in boxes.enumerated() {
                for b in boxes[(i + 1)...] {
                    let apart = a.3 <= b.1 || b.3 <= a.1 || a.4 <= b.2 || b.4 <= a.2
                    #expect(apart, "\(name) \(size): \(a.0) and \(b.0)")
                }
            }
            // Each dial's label sits above its percentage (or pill).
            for dial in layout.dials {
                let below = layout.texts.filter { $0.x <= Int(dial.center.x) && Int(dial.center.x) <= $0.x + $0.width
                    && Double($0.baseline) > dial.center.y && $0.baseline <= layout.groups[dial.group].frame.maxY }
                #expect(below.count == 2, "\(name) \(size): \(dial.label)")
                if below.count == 2 {
                    let percent = below.max { $0.baseline < $1.baseline }!
                    #expect(Double(percent.baseline - DashboardLayout.capHeight(percent.font))
                        > dial.center.y + dial.radius / 2, "\(name) \(size): \(dial.label)")
                }
            }
        }
    }

    @Test("Every plan combination draws all its dials, 5h left of 7d, with nothing left over", arguments: allSizes)
    func combinations(size: (width: Int, height: Int)) {
        for (name, labels) in [("two", ["3d", "3d"]), ("fresh", ["2h", "3d", "3d"]),
                               ("three", ["3d", "4h", "3d"]), ("four", ["2h", "3d", "4h", "3d"])] {
            let layout = layout(name, size.width, size.height)
            #expect(layout.dials.map(\.label) == labels, "\(name) \(size)")
            #expect(layout.logos.count == labels.count, "\(name) \(size)")
            #expect(!layout.texts.contains { $0.string.hasPrefix("+") }, "\(name) \(size)")
            for group in layout.groups.indices {
                let dials = layout.dials.filter { $0.group == group }
                #expect(zip(dials, dials.dropFirst()).allSatisfy { $0.center.x < $1.center.x }, "\(name) \(size)")
            }
        }
    }

    @Test("A rendered dashboard is 1-bit at the logical size and packs to a native frame")
    func renderedFrame() {
        let state = F.states["fresh"]!
        let landscape = DashboardRenderer.render(state, width: 400, height: 300)
        #expect(landscape.bitmap.width == 400 && landscape.bitmap.height == 300)
        #expect(landscape.bitmap.blackCount > 1000)
        #expect(landscape.frame(rotation: .r0).count == 15000)
        #expect(landscape.frame(rotation: .r180) == landscape.bitmap.rotated(.r180).packed())

        let size = PanelRotation.r90.logicalSize(nativeWidth: 400, nativeHeight: 300)
        let portrait = DashboardRenderer.render(state, width: size.width, height: size.height)
        #expect(portrait.bitmap.width == 300)
        #expect(portrait.frame(rotation: .r90).count == 15000)

        // Rendering is deterministic.
        let again = DashboardRenderer.render(state, width: 400, height: 300)
        #expect(again.bitmap == landscape.bitmap)
        #expect(again.contentHash == landscape.contentHash)
    }

    @Test("A needle is drawn in black where the layout puts it, and none for an expired window")
    func needlePixels() throws {
        let rendered = DashboardRenderer.render(F.states["expired"]!, width: 400, height: 300)
        func black(_ point: DashboardLayout.Point) -> Bool {
            rendered.bitmap.black[Int(point.y) * rendered.bitmap.width + Int(point.x)]
        }
        func along(_ dial: DashboardLayout.Dial, angle: Double, fraction: Double) -> DashboardLayout.Point {
            let theta = angle * .pi / 180
            return .init(x: dial.center.x + dial.radius * fraction * cos(theta),
                         y: dial.center.y + dial.radius * fraction * sin(theta))
        }
        let live = rendered.layout.dials[1]
        let angle = try #require(live.needleAngle)
        #expect(black(along(live, angle: angle, fraction: 0.5)))
        // The expired dial has nothing where a needle at 50% would be.
        let expired = rendered.layout.dials[0]
        #expect(!black(along(expired, angle: DashboardLayout.angle(left: 0.5), fraction: 0.5)))
    }

    @Test("PNG round-trips the 1-bit image")
    func pngRoundTrip() throws {
        let rendered = DashboardRenderer.render(F.states["four"]!, width: 400, height: 300)
        #expect(try MonoBitmap(png: rendered.bitmap.pngData()) == rendered.bitmap)
    }
}

/// Golden PNGs in helper/Fixtures/render, reviewed once by a human and then
/// frozen. To re-record after an intended change:
///
///     cd helper && LIMITS_RECORD_SNAPSHOTS=1 swift test --filter RenderSnapshot
///
/// On a mismatch the actual image is written to
/// `$TMPDIR/limits-render-snapshots/` for comparison.
@Suite("Render: snapshots")
struct RenderSnapshotTests {
    typealias F = DashboardFixtures

    static var recording: Bool { ProcessInfo.processInfo.environment["LIMITS_RECORD_SNAPSHOTS"] == "1" }

    @Test(
        "Golden PNG",
        arguments: ["two", "fresh", "three", "four", "one", "stale", "allStale", "expired", "na"], DashboardFixtures.sizes
    )
    func snapshot(name: String, size: (width: Int, height: Int)) throws {
        let rendered = DashboardRenderer.render(F.states[name]!, width: size.width, height: size.height)
        let file = "render/dashboard-\(name)-\(size.width)x\(size.height).png"
        let url = fixtureURL(file)

        if Self.recording {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try rendered.bitmap.pngData().write(to: url)
            print("Recorded \(file)")
            return
        }

        guard let data = try? Data(contentsOf: url) else {
            Issue.record("Missing \(file). Record it with LIMITS_RECORD_SNAPSHOTS=1 swift test --filter RenderSnapshot")
            return
        }
        let golden = try MonoBitmap(png: data)
        if golden != rendered.bitmap {
            let failures = FileManager.default.temporaryDirectory.appendingPathComponent("limits-render-snapshots")
            try? FileManager.default.createDirectory(at: failures, withIntermediateDirectories: true)
            let actual = failures.appendingPathComponent(url.lastPathComponent)
            try? rendered.bitmap.pngData().write(to: actual)
            let differing = golden.width == rendered.bitmap.width && golden.height == rendered.bitmap.height
                ? zip(golden.black, rendered.bitmap.black).filter { $0 != $1 }.count
                : -1
            Issue.record("\(file) differs (\(differing) pixels). Actual image: \(actual.path)")
        }
    }
}
