import CoreGraphics
import CoreText
import Foundation

/// Places `DashboardContent` on a canvas of a given logical size and returns
/// a flat list of what to draw: filled shapes (polygons, filled with the
/// even-odd rule), text runs and logos, in pixels with y growing downward.
///
/// The design baseline is 400×300. Every length is scaled by
/// `min(shortSide / 300, longSide / 400)`, so 800×480 draws at 1.6×, and a
/// portrait canvas (300×400, 480×800) uses the same scale as its landscape
/// twin. Font sizes are whole points.
///
/// The screen has no frames, header, clock or timestamps. Each window gets a
/// column with a dial (the window label under its hub), the percent left in
/// large type, and the provider's logo. In landscape every column is equally
/// wide and the providers sit side by side; in portrait each provider gets a
/// row of its own. A stale dial has no needle and a black `stale` pill in
/// place of the number. A provider without data gets one column with `N/A`
/// and its logo. When columns would get narrower than a minimum, the last
/// dials of the provider with the most are left out and `+N` follows its last
/// logo.
///
/// A dial is a fuel gauge sweeping 240°: 0% left at the lower left (`E`),
/// through the top, to 100% left at the lower right (`F`). It has a rim, ticks
/// every 10% (longer at 0, 50 and 100), a heavy low band from 0% to 20% left
/// at the left end, and a filled triangular needle on a round hub.
public struct DashboardLayout: Sendable {
    /// Part of the content hash: bump it whenever the drawing changes.
    public static let version = 2

    public static let baseWidth = 400
    public static let baseHeight = 300

    /// Where a dial's sweep starts (0% left), in degrees clockwise from
    /// 3 o'clock on screen, and how far it turns.
    public static let startAngle = 150.0
    public static let sweep = 240.0
    /// The low band runs from empty to this fraction left.
    public static let lowBand = 0.2

    public struct Font: Sendable, Hashable {
        public var name: String
        public var size: Int

        /// Numbers: DIN Alternate Bold.
        public static func number(_ size: Int) -> Font { Font(name: "DINAlternate-Bold", size: size) }
        /// Labels: Avenir Next Demi Bold.
        public static func label(_ size: Int) -> Font { Font(name: "AvenirNext-DemiBold", size: size) }
        /// A dial's `E` and `F`: Avenir Next Bold.
        public static func end(_ size: Int) -> Font { Font(name: "AvenirNext-Bold", size: size) }
    }

    public enum Ink: Sendable, Hashable {
        case black
        case white
    }

    public struct Point: Sendable, Hashable {
        public var x: Double
        public var y: Double

        public init(x: Double, y: Double) {
            self.x = x
            self.y = y
        }
    }

    /// A text run. `x` is the left edge of the (possibly truncated) text and
    /// `baseline` its baseline, both in pixels from the top left.
    public struct Text: Sendable, Hashable {
        public var string: String
        public var font: Font
        public var x: Int
        public var baseline: Int
        public var width: Int
        public var ink: Ink
    }

    public struct Rect: Sendable, Hashable {
        public var x: Int
        public var y: Int
        public var width: Int
        public var height: Int

        public var maxX: Int { x + width }
        public var maxY: Int { y + height }
    }

    /// A filled area: one or more closed polygons, filled with the even-odd
    /// rule so an inner polygon would cut a hole.
    public struct Shape: Sendable, Hashable {
        public var paths: [[Point]]
        public var ink: Ink
    }

    /// A provider's logo, scaled into `rect`.
    public struct Logo: Sendable, Hashable {
        public var provider: String
        public var rect: Rect
    }

    public struct Dial: Sendable, Hashable {
        /// Which provider group it is in.
        public var group: Int
        public var center: Point
        public var radius: Double
        public var label: String
        public var kind: DashboardContent.Dial.Kind
        /// The needle's direction in degrees clockwise from 3 o'clock, from
        /// `startAngle` (0% left) to `startAngle + sweep` (100% left); `nil`
        /// when there is no needle.
        public var needleAngle: Double?
        public var needleTip: Point?
    }

    /// The part of the screen one provider's columns take. Nothing marks it
    /// on screen.
    public struct Group: Sendable, Hashable {
        public var id: String
        public var name: String
        public var frame: Rect
        /// Dials left out for lack of room.
        public var hiddenDials: Int
    }

    public let width: Int
    public let height: Int
    public let scale: Double
    /// Providers stacked in rows (the canvas is taller than wide).
    public let portrait: Bool
    public private(set) var shapes: [Shape] = []
    public private(set) var texts: [Text] = []
    public private(set) var logos: [Logo] = []
    public private(set) var groups: [Group] = []
    public private(set) var dials: [Dial] = []
    /// The black `stale` pills, for tests.
    public private(set) var pills: [Rect] = []

    /// The scale for a canvas: 1 at 400×300 and 300×400, 1.6 at 800×480.
    public static func scale(width: Int, height: Int) -> Double {
        let short = Double(min(width, height)), long = Double(max(width, height))
        return max(0.5, min(short / Double(baseHeight), long / Double(baseWidth)))
    }

    /// The needle's angle for a fraction left, clamped to 0...1.
    public static func angle(left: Double) -> Double {
        startAngle + sweep * min(1, max(0, left))
    }

    public init(content: DashboardContent, width: Int, height: Int) {
        self.width = width
        self.height = height
        scale = Self.scale(width: width, height: height)
        portrait = height > width
        build(content)
    }

    // MARK: - Building

    /// A baseline length scaled to whole pixels, at least 1.
    private func px(_ value: Double) -> Int {
        max(1, Int((value * scale).rounded()))
    }

    private mutating func build(_ content: DashboardContent) {
        let top = 0
        let providers = content.providers
        guard !providers.isEmpty, height - top > px(60), width > px(60) else { return }

        // Columns: one per dial, one for a provider without data. Leave out
        // the last dials of the provider that shows the most (the later one
        // on a tie) until every column is at least `minColumn` wide.
        let minColumn = px(60)
        var shown = providers.map { max(1, $0.dials.count) }
        if portrait {
            let capacity = max(1, width / minColumn)
            shown = shown.map { min($0, capacity) }
        } else {
            let capacity = max(providers.count, width / minColumn)
            while shown.reduce(0, +) > capacity {
                guard let index = shown.indices.reversed().max(by: { shown[$0] < shown[$1] }),
                      shown[index] > 1 else { break }
                shown[index] -= 1
            }
        }

        // Each provider's part of the screen.
        var frames: [Rect] = []
        if portrait {
            let rowHeight = Double(height - top) / Double(providers.count)
            for index in providers.indices {
                let y0 = top + Int((Double(index) * rowHeight).rounded())
                let y1 = top + Int((Double(index + 1) * rowHeight).rounded())
                frames.append(Rect(x: 0, y: y0, width: width, height: y1 - y0))
            }
        } else {
            let column = Double(width) / Double(shown.reduce(0, +))
            var start = 0
            for count in shown {
                let x0 = Int((column * Double(start)).rounded())
                let x1 = Int((column * Double(start + count)).rounded())
                frames.append(Rect(x: x0, y: top, width: x1 - x0, height: height - top))
                start += count
            }
        }
        let columns = zip(frames, shown).map { Double($0.width) / Double($1) }

        // One dial size, percent size and logo size for the whole screen:
        // the largest that fits every column and every provider's height.
        let capRatio: Double = Double(CTFontGetCapHeight(Self.ctFont(.number(100)))) / 100
        let percentRatio = 0.83
        let dialDepth = 1.55 // the dial's height below its top, in radii, label included
        let maxLogo = Double(px(40))
        let minGap = Double(px(8))
        var radius = Double.infinity
        for (index, frame) in frames.enumerated() {
            let byWidth = columns[index] / 2 - Double(px(6))
            let depth: Double = dialDepth + percentRatio * capRatio
            let byHeight: Double = (Double(frame.height) - maxLogo - 4 * minGap) / depth
            radius = min(radius, byWidth, byHeight)
        }
        radius = max(Double(px(10)), radius.rounded(.down))
        let logoSize = Int(min(maxLogo, (radius * 0.67).rounded()))

        let percents = providers.flatMap(\.dials).filter { $0.kind != .stale }.map(\.percent)
            + [DashboardContent.Provider.noData, "100%"]
        let narrowest = Int(columns.min() ?? 0) - px(4)
        var percentSize = clamp(Int(radius * percentRatio), px(12), px(72))
        while percentSize > px(10),
              percents.map({ Self.measure($0, .number(percentSize)) }).max() ?? 0 > narrowest {
            percentSize -= 1
        }
        let percentFont = Font.number(percentSize)
        let percentCap = Double(Self.capHeight(percentFont))
        let labelFont = Font.label(clamp(Int(radius * 0.28), px(9), px(22)))
        let endFont = Font.end(clamp(Int(radius * 0.233), px(8), px(18)))
        let pillFont = Font.label(clamp(Int(radius * 0.33), px(9), px(26)))

        for (index, provider) in providers.enumerated() {
            let frame = frames[index]
            let hidden = provider.dials.count - min(provider.dials.count, shown[index])
            groups.append(Group(id: provider.id, name: provider.name, frame: frame, hiddenDials: hidden))

            // Spread the slack above the dial, between dial and percent,
            // between percent and logo, and below the logo.
            let slack = max(0, Double(frame.height) - radius * dialDepth - percentCap - Double(logoSize))
            let dialTop = Double(frame.y) + slack * 0.21
            let centerY = dialTop + radius
            let percentBaseline = dialTop + radius * dialDepth + slack * 0.30 + percentCap
            let logoTop = Int((percentBaseline + slack * 0.23).rounded())

            let count = provider.dials.isEmpty ? 1 : shown[index]
            for column in 0..<count {
                let centerX = Double(frame.x) + columns[index] * (Double(column) + 0.5)
                if provider.dials.isEmpty {
                    place(DashboardContent.Provider.noData, font: percentFont, centerX: centerX,
                          centerY: Int(((dialTop + percentBaseline) / 2).rounded()),
                          maxWidth: Int(columns[index]) - px(4))
                } else {
                    let dial = provider.dials[column]
                    addDial(dial, group: index, center: Point(x: centerX, y: centerY), radius: radius,
                            labelFont: labelFont, endFont: endFont)
                    if dial.kind == .stale {
                        addPill(dial.percent, font: pillFont, centerX: centerX,
                                centerY: percentBaseline - percentCap / 2, radius: radius,
                                maxWidth: columns[index] - Double(px(4)))
                    } else {
                        place(dial.percent, font: percentFont, centerX: centerX,
                              baseline: Int(percentBaseline.rounded()), maxWidth: Int(columns[index]) - px(4))
                    }
                }
                let logo = Rect(x: Int((centerX - Double(logoSize) / 2).rounded()), y: logoTop,
                                width: logoSize, height: logoSize)
                if ProviderLogo.has(provider.id) {
                    logos.append(Logo(provider: provider.id, rect: logo))
                } else {
                    place(provider.name, font: labelFont, centerX: centerX, centerY: logo.y + logo.height / 2,
                          maxWidth: Int(columns[index]) - px(4))
                }
                if hidden > 0, column == count - 1 {
                    let x = logo.maxX + px(4)
                    place("+\(hidden)", font: labelFont, x: x, centerY: logo.y + logo.height / 2,
                          maxWidth: frame.maxX - x)
                }
            }
        }
    }

    private mutating func addDial(
        _ dial: DashboardContent.Dial, group: Int, center: Point, radius r: Double, labelFont: Font, endFont: Font
    ) {
        let start = Self.startAngle, end = Self.startAngle + Self.sweep
        let rim = Double(px(2))
        let inset = Double(px(3))
        var paths: [[Point]] = []

        // Rim.
        paths.append(Self.annulus(center, outer: r, inner: r - rim, from: start, to: end))
        // Low band at the empty end.
        let band = max(Double(px(3)), r / 9)
        paths.append(Self.annulus(center, outer: r - inset, inner: r - inset - band,
                                  from: start, to: Self.angle(left: Self.lowBand)))
        shapes.append(Shape(paths: paths, ink: .black))
        // Ticks every 10%, longer and heavier at 0, 50 and 100.
        for step in 0...10 {
            let major = step % 5 == 0
            let length = r * (major ? 0.16 : 0.09)
            let thickness = Double(major ? px(3) : px(2))
            let angle = Self.angle(left: Double(step) / 10)
            shapes.append(Shape(
                paths: [Self.spoke(center, angle: angle, from: r - inset - length, to: r - inset,
                                   width: thickness)],
                ink: .black))
        }
        // Needle and hub.
        let halfBase = max(Double(px(2)), r * 0.07)
        var needleAngle: Double?, tip: Point?
        if let left = dial.left {
            let angle = Self.angle(left: left)
            let theta = angle * .pi / 180, normal = theta + .pi / 2
            let point = Point(x: center.x + r * 0.78 * cos(theta), y: center.y + r * 0.78 * sin(theta))
            shapes.append(Shape(paths: [[
                point,
                Point(x: center.x + halfBase * cos(normal), y: center.y + halfBase * sin(normal)),
                Point(x: center.x - halfBase * cos(normal), y: center.y - halfBase * sin(normal)),
            ]], ink: .black))
            needleAngle = angle
            tip = point
            let hub = max(Double(px(3)), halfBase * 1.6)
            shapes.append(Shape(paths: [Self.arc(center, radius: hub, from: 0, to: 360)], ink: .black))
        }

        place(dial.label, font: labelFont, centerX: center.x, centerY: Int((center.y + r * 0.42).rounded()),
              maxWidth: Int(r * 0.8)) // clear of E and F
        // E and F inside the arc at each end, a little below the end ticks.
        for (letter, angle) in [("E", Self.startAngle), ("F", Self.startAngle + Self.sweep)] {
            let theta = angle * .pi / 180
            place(letter, font: endFont, centerX: center.x + r * 0.62 * cos(theta),
                  centerY: Int((center.y + r * 0.62 * sin(theta) + r * 0.05).rounded()), maxWidth: Int(r))
        }
        dials.append(Dial(group: group, center: center, radius: r, label: dial.label, kind: dial.kind,
                          needleAngle: needleAngle, needleTip: tip))
    }

    /// A black pill with white text, centred on (`centerX`, `centerY`):
    /// `stale` in place of a dial's number.
    private mutating func addPill(
        _ string: String, font: Font, centerX: Double, centerY: Double, radius r: Double, maxWidth: Double
    ) {
        let height = (r * 0.53).rounded()
        let padding = r * 0.47
        let fitted = Self.truncate(string, font, maxWidth: Int(maxWidth - padding))
        let width = min(maxWidth, Double(Self.measure(fitted, font)) + padding)
        let x0 = centerX - width / 2, y0 = centerY - height / 2
        shapes.append(Shape(
            paths: [Self.roundedRect(x0: x0, y0: y0, x1: x0 + width, y1: y0 + height, radius: height / 2)],
            ink: .black))
        place(fitted, font: font, centerX: centerX, centerY: Int(centerY.rounded()), maxWidth: Int(width), ink: .white)
        pills.append(Rect(x: Int(x0.rounded()), y: Int(y0.rounded()), width: Int(width.rounded()),
                          height: Int(height)))
    }

    private func clamp(_ value: Int, _ low: Int, _ high: Int) -> Int {
        min(max(value, low), max(low, high))
    }

    // MARK: - Geometry

    /// Points along a circle from `from` to `to` degrees, clockwise on screen
    /// (y grows downward), close enough that the chords do not show.
    static func arc(_ center: Point, radius: Double, from: Double, to: Double) -> [Point] {
        let span = (to - from) * .pi / 180
        let steps = max(4, Int((abs(span) * radius / 1.5).rounded(.up)))
        return (0...steps).map { step in
            let theta = (from + (to - from) * Double(step) / Double(steps)) * .pi / 180
            return Point(x: center.x + radius * cos(theta), y: center.y + radius * sin(theta))
        }
    }

    /// The band between two radii over an angle range.
    static func annulus(_ center: Point, outer: Double, inner: Double, from: Double, to: Double) -> [Point] {
        arc(center, radius: outer, from: from, to: to) + arc(center, radius: inner, from: from, to: to).reversed()
    }

    /// A rounded rectangle's outline as a polygon, clockwise from the top left.
    static func roundedRect(x0: Double, y0: Double, x1: Double, y1: Double, radius: Double) -> [Point] {
        let r = max(0, min(radius, (x1 - x0) / 2, (y1 - y0) / 2))
        return arc(Point(x: x0 + r, y: y0 + r), radius: r, from: 180, to: 270)
            + arc(Point(x: x1 - r, y: y0 + r), radius: r, from: 270, to: 360)
            + arc(Point(x: x1 - r, y: y1 - r), radius: r, from: 0, to: 90)
            + arc(Point(x: x0 + r, y: y1 - r), radius: r, from: 90, to: 180)
    }

    /// A radial bar of `width` from radius `from` to radius `to` at `angle`.
    static func spoke(_ center: Point, angle: Double, from: Double, to: Double, width: Double) -> [Point] {
        let theta = angle * .pi / 180
        let dx = cos(theta), dy = sin(theta), nx = -dy * width / 2, ny = dx * width / 2
        let a = Point(x: center.x + dx * from, y: center.y + dy * from)
        let b = Point(x: center.x + dx * to, y: center.y + dy * to)
        return [
            Point(x: a.x + nx, y: a.y + ny), Point(x: b.x + nx, y: b.y + ny),
            Point(x: b.x - nx, y: b.y - ny), Point(x: a.x - nx, y: a.y - ny),
        ]
    }

    // MARK: - Text placement

    @discardableResult
    private mutating func place(
        _ string: String, font: Font, centerX: Double, baseline: Int, maxWidth: Int, ink: Ink = .black
    ) -> Text {
        let fitted = Self.truncate(string, font, maxWidth: maxWidth)
        let width = Self.measure(fitted, font)
        let text = Text(string: fitted, font: font, x: Int((centerX - Double(width) / 2).rounded()),
                        baseline: baseline, width: width, ink: ink)
        if !fitted.isEmpty { texts.append(text) }
        return text
    }

    @discardableResult
    private mutating func place(
        _ string: String, font: Font, x: Int, centerY: Int, maxWidth: Int, ink: Ink = .black
    ) -> Text {
        let fitted = Self.truncate(string, font, maxWidth: maxWidth)
        let text = Text(string: fitted, font: font, x: x, baseline: Self.baseline(font, centerY: centerY),
                        width: Self.measure(fitted, font), ink: ink)
        if !fitted.isEmpty { texts.append(text) }
        return text
    }

    @discardableResult
    private mutating func place(
        _ string: String, font: Font, centerX: Double, centerY: Int, maxWidth: Int, ink: Ink = .black
    ) -> Text {
        place(string, font: font, centerX: centerX, baseline: Self.baseline(font, centerY: centerY),
              maxWidth: maxWidth, ink: ink)
    }

    // MARK: - Text metrics (CoreText)

    /// The CoreText font, created once per name and size: each creation can
    /// be a round trip to the font server, and layout measures text often.
    static func ctFont(_ font: Font) -> CTFont {
        FontCache.shared.font(font)
    }

    static func line(_ string: String, _ font: Font, ink: Ink = .black) -> CTLine {
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): ctFont(font),
            NSAttributedString.Key(kCTForegroundColorAttributeName as String):
                CGColor(gray: ink == .black ? 0 : 1, alpha: 1),
        ]
        return CTLineCreateWithAttributedString(NSAttributedString(string: string, attributes: attributes))
    }

    /// The advance width of `string` in whole pixels, rounded up.
    public static func measure(_ string: String, _ font: Font) -> Int {
        guard !string.isEmpty else { return 0 }
        return Int(CTLineGetTypographicBounds(line(string, font), nil, nil, nil).rounded(.up))
    }

    /// The height of capital letters and digits, in whole pixels.
    static func capHeight(_ font: Font) -> Int {
        Int(CTFontGetCapHeight(ctFont(font)).rounded())
    }

    /// The baseline that centres capital letters and digits on `centerY`.
    static func baseline(_ font: Font, centerY: Int) -> Int {
        centerY + Int((CTFontGetCapHeight(ctFont(font)) / 2).rounded())
    }

    /// `string`, shortened with a trailing `…` until it fits `maxWidth`.
    static func truncate(_ string: String, _ font: Font, maxWidth: Int) -> String {
        guard maxWidth > 0 else { return "" }
        if measure(string, font) <= maxWidth { return string }
        var characters = Array(string)
        while !characters.isEmpty {
            characters.removeLast()
            let candidate = String(characters).trimmingCharacters(in: .whitespaces) + "…"
            if measure(candidate, font) <= maxWidth { return candidate }
        }
        return ""
    }
}

/// CoreText fonts by name and size. CTFont is immutable and safe to share.
private final class FontCache: @unchecked Sendable {
    static let shared = FontCache()
    private let lock = NSLock()
    private var fonts: [DashboardLayout.Font: CTFont] = [:]

    func font(_ font: DashboardLayout.Font) -> CTFont {
        lock.lock()
        defer { lock.unlock() }
        if let cached = fonts[font] { return cached }
        let created = CTFontCreateWithName(font.name as CFString, CGFloat(font.size), nil)
        fonts[font] = created
        return created
    }
}
