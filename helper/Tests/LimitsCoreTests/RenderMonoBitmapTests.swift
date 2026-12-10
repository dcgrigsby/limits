import Foundation
import Testing
@testable import LimitsCore

/// MonoBitmap: MONO bit order, row padding, rotations, and the frames
/// py-opendisplay produced for the test card (helper/Fixtures/opendisplay).
@Suite("Render: MonoBitmap")
struct RenderMonoBitmapTests {
    /// A bitmap from rows of `#` (black) and `.` (white).
    static func bitmap(_ rows: [String]) -> MonoBitmap {
        let width = rows.first?.count ?? 0
        return MonoBitmap(width: width, height: rows.count, black: rows.flatMap { $0.map { $0 == "#" } })
    }

    static func rows(_ bitmap: MonoBitmap) -> [String] {
        (0..<bitmap.height).map { y in
            String((0..<bitmap.width).map { bitmap[x: $0, y: y] ? "#" : "." })
        }
    }

    @Test("Bits are most significant first, with 0 for black and 1 for white")
    func bitOrder() {
        #expect([UInt8](Self.bitmap(["#......."]).packed()) == [0x7F])
        #expect([UInt8](Self.bitmap([".......#"]).packed()) == [0xFE])
        #expect([UInt8](Self.bitmap(["#.#.#.#."]).packed()) == [0x55])
        #expect([UInt8](Self.bitmap(["........"]).packed()) == [0xFF])
        #expect([UInt8](Self.bitmap(["########"]).packed()) == [0x00])
        #expect([UInt8](Self.bitmap(["########", "........"]).packed()) == [0x00, 0xFF])
    }

    @Test("Rows are padded to whole bytes with 0 bits")
    func rowPadding() {
        let white = MonoBitmap(width: 10, height: 2)
        #expect(white.bytesPerPackedRow == 2)
        #expect([UInt8](white.packed()) == [0xFF, 0xC0, 0xFF, 0xC0])

        let black = Self.bitmap(["##########", "##########"])
        #expect([UInt8](black.packed()) == [0x00, 0x00, 0x00, 0x00])

        // The 9th pixel (first of the second byte) is black on row 1 only.
        let ninth = Self.bitmap(["..........", "........#."])
        #expect([UInt8](ninth.packed()) == [0xFF, 0xC0, 0xFF, 0x40])

        #expect(MonoBitmap(width: 1, height: 3).packed().count == 3)
        #expect(MonoBitmap(width: 300, height: 400).packed().count == 38 * 400)
    }

    @Test("Packing and unpacking round-trip, ignoring padding bits")
    func unpackRoundTrip() {
        let image = Self.bitmap(["#.#..#.##.#", "..##....#..", "#.........#"])
        #expect(MonoBitmap(packed: image.packed(), width: 11, height: 3) == image)
    }

    @Test("Rotations turn clockwise by quarter turns")
    func rotations() {
        let image = Self.bitmap([
            "##.",
            "#..",
        ])
        #expect(Self.rows(image.rotated(.r0)) == ["##.", "#.."])
        #expect(Self.rows(image.rotated(.r90)) == ["##", ".#", ".."])
        #expect(Self.rows(image.rotated(.r180)) == ["..#", ".##"])
        #expect(Self.rows(image.rotated(.r270)) == ["..", "#.", "##"])

        #expect(image.rotated(.r90).rotated(.r90) == image.rotated(.r180))
        #expect(image.rotated(.r90).rotated(.r270) == image)
        #expect(image.rotated(.r90).rotated(.r90).rotated(.r90).rotated(.r90) == image)
        #expect(image.rotated(.r270).width == 2 && image.rotated(.r270).height == 3)
    }

    @Test("A rotated frame of a padded width packs at the native size")
    func rotatedFramePadding() {
        // Logical 2×10 on a 10×2 panel at 90°: native rows are 10 pixels, 2 bytes.
        let logical = MonoBitmap(width: 2, height: 10, black: (0..<20).map { $0 == 0 })
        let frame = logical.frame(rotation: .r90)
        // Logical (0, 0) lands at native (9, 0): the second byte's second bit.
        #expect([UInt8](frame) == [0xFF, 0x80, 0xFF, 0xC0])
    }

    @Test("Rotation indexes, degrees and logical sizes")
    func panelRotation() {
        #expect(PanelRotation(quarterTurns: 5) == .r90)
        #expect(PanelRotation(quarterTurns: -1) == .r270)
        #expect(PanelRotation(degrees: 180) == .r180)
        #expect(PanelRotation(degrees: 45) == nil)
        #expect(PanelRotation.r270.degrees == 270)
        #expect(PanelRotation.r0.logicalSize(nativeWidth: 400, nativeHeight: 300) == (400, 300))
        #expect(PanelRotation.r90.logicalSize(nativeWidth: 400, nativeHeight: 300) == (300, 400))
        #expect(PanelRotation.r180.logicalSize(nativeWidth: 800, nativeHeight: 480) == (800, 480))
        #expect(PanelRotation.r270.logicalSize(nativeWidth: 800, nativeHeight: 480) == (480, 800))
    }

    @Test("Thresholding: darker than 128 is black")
    func threshold() {
        let image = MonoBitmap(gray: [0, 127, 128, 255, 9, 9], width: 4, height: 1, bytesPerRow: 6)
        #expect(Self.rows(image) == ["##.."])
    }

    @Test("The content hash is stable and follows every pixel")
    func contentHash() {
        let image = Self.bitmap(["#......."])
        #expect(image.contentHash == "d036cf7257b10f54b4c0239980fc3ee4ac1cdaa1157e0d4412732ce6e6c98ccc")
        #expect(Self.bitmap(["#......."]).contentHash == image.contentHash)
        #expect(Self.bitmap(["##......"]).contentHash != image.contentHash)
        #expect(Self.bitmap(["#...", "...."]).contentHash != Self.bitmap(["#.......", "........"]).contentHash)
    }

    @Test("PBM round-trips, including a width with padding bits")
    func pbmRoundTrip() throws {
        let card = try MonoBitmap(pbm: Data(contentsOf: fixtureURL("opendisplay/images/testcard-300x400.pbm")))
        #expect(card.width == 300 && card.height == 400)
        #expect(try MonoBitmap(pbm: card.pbmData()) == card)
        #expect(throws: MonoBitmap.PBMError.notP4) { try MonoBitmap(pbm: Data("P1\n1 1\n1".utf8)) }
        #expect(throws: MonoBitmap.PBMError.truncated) { try MonoBitmap(pbm: Data("P4\n16 2\n\u{0}".utf8)) }
    }

    @Test(
        "Frames match py-opendisplay byte for byte",
        arguments: [(400, 300), (800, 480)], PanelRotation.allCases
    )
    func goldenFrames(panel: (width: Int, height: Int), rotation: PanelRotation) throws {
        let logical = rotation.logicalSize(nativeWidth: panel.width, nativeHeight: panel.height)
        let source = try MonoBitmap(pbm: Data(contentsOf: fixtureURL(
            "opendisplay/images/testcard-\(logical.width)x\(logical.height).pbm"
        )))
        let expected = try Data(contentsOf: fixtureURL(
            "opendisplay/frames/testcard-\(panel.width)x\(panel.height)-r\(rotation.degrees).bin"
        ))
        let frame = source.frame(rotation: rotation)
        #expect(frame.count == panel.width * panel.height / 8)
        #expect(frame == expected)
    }
}
