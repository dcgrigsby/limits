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
        _ label: String, minutes: Int?, remaining: Double, resetsIn: TimeInterval?, scope: String? = nil
    ) -> UsageWindow {
        UsageWindow(
            id: "\(scope ?? "all"):\(minutes ?? 0)",
            label: label,
            minutes: minutes,
            scope: scope,
            usedPercent: 100 - remaining,
            remainingPercent: remaining,
            resetsAt: resetsIn.map { now.addingTimeInterval($0) }
        )
    }

    static let hour: TimeInterval = 3600

    static func claude(fetchedAgo: TimeInterval = 120, fiveHourResetsIn: TimeInterval = 2 * hour + 39 * 60)
        -> ProviderSnapshot {
        ProviderSnapshot(
            windows: [
                window("5h", minutes: 300, remaining: 64, resetsIn: fiveHourResetsIn),
                window("7d", minutes: 10080, remaining: 81, resetsIn: 4 * 24 * hour - 101 * 60),
            ],
            plan: "max",
            fetchedAt: now.addingTimeInterval(-fetchedAgo),
            source: "claude-statusline"
        )
    }

    static func codex(fetchedAgo: TimeInterval = 60) -> ProviderSnapshot {
        ProviderSnapshot(
            windows: [
                window("5h", minutes: 300, remaining: 92, resetsIn: 4 * hour + 19 * 60),
                window("7d", minutes: 10080, remaining: 35, resetsIn: 3 * 24 * hour + 5 * hour),
            ],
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

    /// The snapshot states from the plan.
    static let states: [String: DisplayState] = [
        "fresh": state(claude: claude(), codex: codex()),
        // Claude Code has not run for two hours; Codex is current.
        "stale": state(claude: claude(fetchedAgo: 2 * hour), codex: codex()),
        // Claude's 5-hour window reset 20 minutes ago.
        "expired": state(claude: claude(fiveHourResetsIn: -20 * 60), codex: codex()),
        // Claude has never been collected; Codex failed before its first success.
        "na": state(claude: nil, codex: ProviderSnapshot(error: "network", errorAt: now)),
        "many": state(
            claude: ProviderSnapshot(
                windows: [
                    window("5h", minutes: 300, remaining: 64, resetsIn: 2 * hour),
                    window("7d", minutes: 10080, remaining: 81, resetsIn: 4 * 24 * hour),
                    window("Opus 7d", minutes: 10080, remaining: 12, resetsIn: 4 * 24 * hour, scope: "Opus"),
                    window("Sonnet 7d", minutes: 10080, remaining: 3, resetsIn: 4 * 24 * hour, scope: "Sonnet"),
                ],
                plan: "max",
                fetchedAt: now
            ),
            codex: ProviderSnapshot(
                windows: [
                    window("5h", minutes: 300, remaining: 92, resetsIn: 4 * hour),
                    window("7d", minutes: 10080, remaining: 35, resetsIn: 3 * 24 * hour),
                    window("Spark 5h", minutes: 300, remaining: 100, resetsIn: 5 * hour, scope: "Spark"),
                    window("Spark 7d", minutes: 10080, remaining: 0, resetsIn: 6 * 24 * hour, scope: "Spark"),
                ],
                plan: "pro",
                fetchedAt: now
            )
        ),
    ]

    static let sizes = [(400, 300), (800, 480)]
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
        DashboardContent(state: F.states[name]!, clock: F.clock)
    }

    @Test("Fresh data: percent left, clock-time resets, plan, no markers")
    func fresh() {
        let content = content("fresh")
        #expect(content.title == "Limits")
        #expect(content.updated == "Updated 10:41 AM")
        let claude = content.blocks[0]
        #expect(claude.name == "Claude" && claude.plan == "Max" && claude.note == nil)
        #expect(claude.rows.map(\.percent) == ["64%", "81%"])
        #expect(claude.rows.map(\.reset) == ["1:20 PM", "Mon 9:00 AM"])
        #expect(claude.rows.map(\.fill) == [0.64, 0.81])
        #expect(claude.rows.allSatisfy { $0.kind == .fresh })
        #expect(content.blocks[1].rows.map(\.reset) == ["3:00 PM", "Sun 3:41 PM"])
    }

    @Test("Stale data: ~ before each percentage and the fetch time in the heading")
    func stale() {
        let claude = content("stale").blocks[0]
        #expect(claude.rows.map(\.percent) == ["~64%", "~81%"])
        #expect(claude.rows.allSatisfy { $0.kind == .stale })
        #expect(claude.note == "~ as of 8:41 AM")
        #expect(content("stale").blocks[1].note == nil)

        // Fetched more than a day ago: the weekday is shown too.
        let old = DashboardContent(
            state: F.state(claude: F.claude(fetchedAgo: 30 * F.hour), codex: nil), clock: F.clock
        )
        #expect(old.blocks[0].note == "~ as of Wed 4:41 AM")
        // Windows with no fetch time are stale too.
        var undated = F.claude()
        undated.fetchedAt = nil
        let noTime = DashboardContent(state: F.state(claude: undated, codex: nil), clock: F.clock)
        #expect(noTime.blocks[0].note == "~ stale")
    }

    @Test("Expired window: — for percent and reset, outline-only bar")
    func expired() {
        let row = content("expired").blocks[0].rows[0]
        #expect(row.kind == .expired)
        #expect(row.percent == "—" && row.reset == "—" && row.fill == nil)
        #expect(content("expired").blocks[0].rows[1].kind == .fresh)
    }

    @Test("Never had data: N/A, never 100%")
    func noData() {
        for block in content("na").blocks {
            #expect(block.rows.count == 1)
            #expect(block.rows[0].kind == .noData)
            #expect(block.rows[0].percent == "N/A")
            #expect(block.rows[0].fill == nil)
        }
    }

    @Test("The content hash ignores the Updated clock and nothing else")
    func contentHash() {
        let state = F.states["fresh"]!
        var later = state
        later.now = state.now.addingTimeInterval(10 * 60)
        let a = DashboardContent(state: state, clock: F.clock)
        let b = DashboardContent(state: later, clock: F.clock)
        #expect(a.updated != b.updated)
        #expect(a.contentHash(width: 400, height: 300) == b.contentHash(width: 400, height: 300))
        #expect(a.contentHash(width: 400, height: 300) == content("fresh").contentHash(width: 400, height: 300))

        #expect(a.contentHash(width: 400, height: 300) != a.contentHash(width: 800, height: 480))
        #expect(a.contentHash(width: 400, height: 300) != content("stale").contentHash(width: 400, height: 300))

        var changed = state
        changed.providers[1].snapshot!.windows[0].remainingPercent = 91
        #expect(DashboardContent(state: changed, clock: F.clock).contentHash(width: 400, height: 300)
            != a.contentHash(width: 400, height: 300))
        #expect(a.contentHash(width: 400, height: 300).count == 64)
    }
}

@Suite("Render: layout and drawing")
struct RenderLayoutTests {
    typealias F = DashboardFixtures

    static let allSizes = [(400, 300), (300, 400), (800, 480), (480, 800)]

    @Test("Scale: 1 at 400×300, 1.6 at 800×480, the same in portrait")
    func scale() {
        #expect(DashboardLayout.scale(width: 400, height: 300) == 1)
        #expect(DashboardLayout.scale(width: 300, height: 400) == 1)
        #expect(DashboardLayout.scale(width: 800, height: 480) == 1.6)
        #expect(DashboardLayout.scale(width: 480, height: 800) == 1.6)
    }

    @Test("Everything stays inside the canvas", arguments: allSizes)
    func inBounds(size: (width: Int, height: Int)) {
        for (name, state) in F.states {
            let layout = DashboardLayout(
                content: DashboardContent(state: state, clock: F.clock), width: size.width, height: size.height
            )
            for text in layout.texts {
                #expect(text.x >= 0 && text.x + text.width <= size.width, "\(name) \(size): \(text.string)")
                #expect(text.baseline > 0 && text.baseline < size.height, "\(name) \(size): \(text.string)")
            }
            for rect in layout.rules + layout.bars.map(\.outline) {
                #expect(rect.x >= 0 && rect.maxX <= size.width && rect.y >= 0 && rect.maxY <= size.height,
                        "\(name) \(size): \(rect)")
            }
            for bar in layout.bars {
                if let fill = bar.fill {
                    #expect(fill.x > bar.outline.x && fill.maxX < bar.outline.maxX)
                    #expect(fill.y > bar.outline.y && fill.maxY < bar.outline.maxY)
                }
            }
        }
    }

    @Test("Bars fill in proportion to percent left")
    func barFill() throws {
        let layout = DashboardLayout(content: DashboardContent(state: F.states["fresh"]!, clock: F.clock),
                                     width: 400, height: 300)
        #expect(layout.bars.count == 4)
        let bar = layout.bars[0]
        let fill = try #require(bar.fill)
        let inner = bar.outline.width - 2 * (fill.x - bar.outline.x)
        #expect(abs(Double(fill.width) - Double(inner) * 0.64) <= 0.5)
        #expect(layout.bars.allSatisfy { $0.pattern == .solid })

        let stale = DashboardLayout(content: DashboardContent(state: F.states["stale"]!, clock: F.clock),
                                    width: 400, height: 300)
        #expect(stale.bars.map(\.pattern) == [.checker, .checker, .solid, .solid])
        let expired = DashboardLayout(content: DashboardContent(state: F.states["expired"]!, clock: F.clock),
                                      width: 400, height: 300)
        #expect(expired.bars[0].fill == nil)
        let na = DashboardLayout(content: DashboardContent(state: F.states["na"]!, clock: F.clock),
                                 width: 400, height: 300)
        #expect(na.bars.isEmpty)
        #expect(na.texts.filter { $0.string == "N/A" }.count == 2)
    }

    @Test("Rows that cannot fit are counted in the heading as +N more")
    func overflow() {
        var claude = F.states["many"]!.providers[0].snapshot!
        claude.windows += (1...6).map {
            F.window("M\($0) 7d", minutes: 10080 + $0, remaining: 50, resetsIn: 3600, scope: "M\($0)")
        }
        let state = F.state(claude: claude, codex: F.states["many"]!.providers[1].snapshot)
        let layout = DashboardLayout(content: DashboardContent(state: state, clock: F.clock), width: 400, height: 300)
        let hidden = layout.hiddenRows
        #expect(hidden.reduce(0, +) > 0)
        #expect(hidden[0] > 0)
        #expect(layout.texts.contains { $0.string.hasPrefix("+\(hidden[0]) more") })
        #expect(layout.bars.count == 14 - hidden.reduce(0, +))
    }

    @Test("A rendered dashboard is 1-bit at the logical size and packs to a native frame")
    func renderedFrame() {
        let state = F.states["fresh"]!
        let landscape = DashboardRenderer.render(state, width: 400, height: 300, clock: F.clock)
        #expect(landscape.bitmap.width == 400 && landscape.bitmap.height == 300)
        #expect(landscape.bitmap.blackCount > 1000)
        #expect(landscape.frame(rotation: .r0).count == 15000)
        #expect(landscape.frame(rotation: .r180) == landscape.bitmap.rotated(.r180).packed())

        let size = PanelRotation.r90.logicalSize(nativeWidth: 400, nativeHeight: 300)
        let portrait = DashboardRenderer.render(state, width: size.width, height: size.height, clock: F.clock)
        #expect(portrait.bitmap.width == 300)
        #expect(portrait.frame(rotation: .r90).count == 15000)

        // Rendering is deterministic.
        let again = DashboardRenderer.render(state, width: 400, height: 300, clock: F.clock)
        #expect(again.bitmap == landscape.bitmap)
        #expect(again.contentHash == landscape.contentHash)
    }

    @Test("PNG round-trips the 1-bit image")
    func pngRoundTrip() throws {
        let rendered = DashboardRenderer.render(F.states["many"]!, width: 400, height: 300, clock: F.clock)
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
        arguments: ["fresh", "stale", "expired", "na", "many"], DashboardFixtures.sizes
    )
    func snapshot(name: String, size: (width: Int, height: Int)) throws {
        let rendered = DashboardRenderer.render(F.states[name]!, width: size.width, height: size.height, clock: F.clock)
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
