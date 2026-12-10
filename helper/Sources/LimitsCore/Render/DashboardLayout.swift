import CoreGraphics
import CoreText
import Foundation

/// Places `DashboardContent` on a canvas of a given logical size and returns
/// a flat list of what to draw: text runs, filled rectangles and bars, in
/// whole pixels with y growing downward.
///
/// The design baseline is 400×300. Every length is scaled by
/// `min(shortSide / 300, longSide / 400)` and rounded to whole pixels, so
/// 800×480 draws at 1.6×, and a portrait canvas (300×400, 480×800) uses the
/// same scale as its landscape twin. Font sizes are whole points.
///
/// The screen, top to bottom: a header with "Limits" and "Updated 10:41 AM"
/// and a rule under it, then one block per provider: a heading line with the
/// name, plan and any note, then one row per window with the label, percent
/// left in large type, a bar (outline plus fill), and the reset clock time.
/// Rows shrink to fit; when even the smallest rows do not fit, the last rows
/// of the longest blocks are left out and the heading says `+N more`.
public struct DashboardLayout: Sendable {
    /// Part of the content hash: bump it whenever the drawing changes.
    public static let version = 1

    public static let baseWidth = 400
    public static let baseHeight = 300

    public struct Font: Sendable, Hashable {
        public var name: String
        public var size: Int

        public static func regular(_ size: Int) -> Font { Font(name: "Helvetica", size: size) }
        public static func bold(_ size: Int) -> Font { Font(name: "Helvetica-Bold", size: size) }
    }

    /// A text run. `x` is the left edge of the (possibly truncated) text and
    /// `baseline` its baseline, both in pixels from the top left.
    public struct Text: Sendable, Hashable {
        public var string: String
        public var font: Font
        public var x: Int
        public var baseline: Int
        public var width: Int
    }

    public struct Rect: Sendable, Hashable {
        public var x: Int
        public var y: Int
        public var width: Int
        public var height: Int

        public var maxX: Int { x + width }
        public var maxY: Int { y + height }
    }

    public enum FillPattern: Sendable, Hashable {
        /// Solid black: current numbers.
        case solid
        /// A 1-pixel checkerboard, which reads as grey: stale numbers.
        case checker
    }

    public struct Bar: Sendable, Hashable {
        public var outline: Rect
        public var thickness: Int
        public var fill: Rect?
        public var pattern: FillPattern
    }

    public let width: Int
    public let height: Int
    public let scale: Double
    public private(set) var texts: [Text] = []
    /// Solid black rectangles, such as the rule under the header.
    public private(set) var rules: [Rect] = []
    public private(set) var bars: [Bar] = []
    /// Rows left out for lack of space, per block.
    public private(set) var hiddenRows: [Int] = []

    /// The scale for a canvas: 1 at 400×300 and 300×400, 1.6 at 800×480.
    public static func scale(width: Int, height: Int) -> Double {
        let short = Double(min(width, height)), long = Double(max(width, height))
        return max(0.5, min(short / Double(baseHeight), long / Double(baseWidth)))
    }

    public init(content: DashboardContent, width: Int, height: Int) {
        self.width = width
        self.height = height
        scale = Self.scale(width: width, height: height)
        build(content)
    }

    // MARK: - Building

    /// A baseline length scaled to whole pixels, at least 1.
    private func px(_ value: Double) -> Int {
        max(1, Int((value * scale).rounded()))
    }

    private mutating func build(_ content: DashboardContent) {
        let margin = px(10)
        let right = width - margin

        // Header.
        let headerHeight = px(26)
        let titleFont = Font.bold(px(20))
        let updatedFont = Font.regular(px(13))
        let headerCenter = margin + headerHeight / 2
        let updated = place(content.updated, font: updatedFont, rightEdge: right, centerY: headerCenter,
                            maxWidth: width / 2)
        place(content.title, font: titleFont, x: margin, centerY: headerCenter,
              maxWidth: updated.x - margin - px(8))
        let ruleThickness = px(1)
        let ruleY = margin + headerHeight
        rules.append(Rect(x: margin, y: ruleY, width: right - margin, height: ruleThickness))

        // Vertical budget for the blocks.
        let top = ruleY + ruleThickness + px(4)
        let headingHeight = px(20)
        let blockGap = px(6)
        let blocks = content.blocks
        guard !blocks.isEmpty else { return }
        let available = height - margin - top
            - blocks.count * headingHeight - (blocks.count - 1) * blockGap
        let idealRow = px(48), minRow = px(26)

        // Trim rows until the smallest rows fit, taking from the block that
        // shows the most rows (the later one on a tie), keeping one per block.
        var shown = blocks.map(\.rows.count)
        let capacity = max(blocks.count, available / minRow)
        while shown.reduce(0, +) > capacity {
            guard let index = shown.indices.reversed().max(by: { shown[$0] < shown[$1] }),
                  shown[index] > 1 else { break }
            shown[index] -= 1
        }
        hiddenRows = zip(blocks, shown).map { $0.rows.count - $1 }
        let rowCount = max(1, shown.reduce(0, +))
        let rowHeight = max(1, min(idealRow, available / rowCount))

        // Row fonts and columns, shared by every block so the bars line up.
        let percentFont = Font.bold(clamp(Int(Double(rowHeight) * 0.6), px(14), px(30)))
        let smallFont = Font.regular(clamp(Int(Double(rowHeight) * 0.42), px(11), px(15)))
        let visible = zip(blocks, shown).flatMap { Array($0.rows.prefix($1)) }
        let gap = px(8)
        let labelWidth = min(px(84), visible.map { Self.measure($0.label, smallFont) }.max() ?? 0)
        let percentWidth = max(
            Self.measure("100%", percentFont),
            visible.map { Self.measure($0.percent, percentFont) }.max() ?? 0
        )
        let resetWidth = min(
            px(110),
            visible.filter { $0.kind != .noData }.map { Self.measure($0.reset, smallFont) }.max() ?? 0
        )
        let percentRight = margin + labelWidth + gap + percentWidth
        let barX = percentRight + gap
        let barRight = right - resetWidth - (resetWidth > 0 ? gap : 0)
        let barHeight = clamp(Int(Double(rowHeight) * 0.38), px(8), px(16))
        let barThickness = px(1)
        let barInset = barThickness + px(1)

        var y = top
        for (index, block) in blocks.enumerated() {
            // Heading: name, plan, and a right-aligned note.
            let headingCenter = y + headingHeight / 2
            var notes: [String] = []
            if hiddenRows[index] > 0 { notes.append("+\(hiddenRows[index]) more") }
            if let note = block.note { notes.append(note) }
            var noteLeft = right
            if !notes.isEmpty {
                let note = place(notes.joined(separator: "  "), font: .regular(px(12)), rightEdge: right,
                                 centerY: headingCenter, maxWidth: (right - margin) / 2)
                noteLeft = note.x - px(8)
            }
            let name = place(block.name, font: .bold(px(15)), x: margin, centerY: headingCenter,
                             maxWidth: noteLeft - margin)
            if let plan = block.plan {
                let planX = name.x + name.width + px(6)
                if noteLeft - planX > px(20) {
                    place(plan, font: .regular(px(13)), x: planX, centerY: headingCenter, maxWidth: noteLeft - planX)
                }
            }
            y += headingHeight

            for row in block.rows.prefix(shown[index]) {
                let center = y + rowHeight / 2
                if !row.label.isEmpty {
                    place(row.label, font: smallFont, x: margin, centerY: center, maxWidth: labelWidth)
                }
                place(row.percent, font: percentFont, rightEdge: percentRight, centerY: center,
                      maxWidth: percentWidth)

                if row.kind == .noData {
                    place(row.reset, font: smallFont, x: barX, centerY: center, maxWidth: right - barX)
                } else {
                    if barRight - barX >= px(12) {
                        let outline = Rect(x: barX, y: center - barHeight / 2, width: barRight - barX, height: barHeight)
                        var fill: Rect?
                        if let fraction = row.fill {
                            let innerWidth = outline.width - 2 * barInset
                            let filled = Int((Double(innerWidth) * min(1, max(0, fraction))).rounded())
                            if filled > 0, outline.height > 2 * barInset {
                                fill = Rect(x: outline.x + barInset, y: outline.y + barInset,
                                            width: filled, height: outline.height - 2 * barInset)
                            }
                        }
                        bars.append(Bar(outline: outline, thickness: barThickness, fill: fill,
                                        pattern: row.kind == .stale ? .checker : .solid))
                    }
                    if resetWidth > 0 {
                        place(row.reset, font: smallFont, rightEdge: right, centerY: center, maxWidth: resetWidth)
                    }
                }
                y += rowHeight
            }
            y += blockGap
        }
    }

    private func clamp(_ value: Int, _ low: Int, _ high: Int) -> Int {
        min(max(value, low), max(low, high))
    }

    @discardableResult
    private mutating func place(_ string: String, font: Font, x: Int, centerY: Int, maxWidth: Int) -> Text {
        let fitted = Self.truncate(string, font, maxWidth: maxWidth)
        let text = Text(string: fitted, font: font, x: x, baseline: Self.baseline(font, centerY: centerY),
                        width: Self.measure(fitted, font))
        if !fitted.isEmpty { texts.append(text) }
        return text
    }

    @discardableResult
    private mutating func place(_ string: String, font: Font, rightEdge: Int, centerY: Int, maxWidth: Int) -> Text {
        let fitted = Self.truncate(string, font, maxWidth: maxWidth)
        let width = Self.measure(fitted, font)
        let text = Text(string: fitted, font: font, x: rightEdge - width,
                        baseline: Self.baseline(font, centerY: centerY), width: width)
        if !fitted.isEmpty { texts.append(text) }
        return text
    }

    // MARK: - Text metrics (CoreText)

    static func ctFont(_ font: Font) -> CTFont {
        CTFontCreateWithName(font.name as CFString, CGFloat(font.size), nil)
    }

    static func line(_ string: String, _ font: Font) -> CTLine {
        let attributes: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): ctFont(font),
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 0, alpha: 1),
        ]
        return CTLineCreateWithAttributedString(NSAttributedString(string: string, attributes: attributes))
    }

    /// The advance width of `string` in whole pixels, rounded up.
    public static func measure(_ string: String, _ font: Font) -> Int {
        guard !string.isEmpty else { return 0 }
        return Int(CTLineGetTypographicBounds(line(string, font), nil, nil, nil).rounded(.up))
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
