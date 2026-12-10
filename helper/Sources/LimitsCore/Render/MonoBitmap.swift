import CryptoKit
import Foundation

/// A quarter-turn rotation, as the OpenDisplay `0x20` display packet gives it:
/// 0, 1, 2 or 3 turns clockwise.
public enum PanelRotation: Int, Sendable, Hashable, Codable, CaseIterable {
    case r0 = 0
    case r90 = 1
    case r180 = 2
    case r270 = 3

    /// The rotation for a quarter-turn index; any integer is taken modulo 4.
    public init(quarterTurns: Int) {
        self = PanelRotation(rawValue: ((quarterTurns % 4) + 4) % 4)!
    }

    /// The rotation for a whole number of degrees: 0, 90, 180 or 270
    /// (or any multiple of 90). Other values give `nil`.
    public init?(degrees: Int) {
        guard degrees % 90 == 0 else { return nil }
        self.init(quarterTurns: degrees / 90)
    }

    public var degrees: Int { rawValue * 90 }

    /// True for 90 and 270, which swap width and height.
    public var swapsAxes: Bool { rawValue % 2 == 1 }

    /// The size to draw at for a panel whose native size is
    /// `nativeWidth × nativeHeight`: the native size for 0 and 180, and the
    /// transposed size for 90 and 270.
    public func logicalSize(nativeWidth: Int, nativeHeight: Int) -> (width: Int, height: Int) {
        swapsAxes ? (nativeHeight, nativeWidth) : (nativeWidth, nativeHeight)
    }
}

/// A 1-bit image: every pixel is black or white.
///
/// Packing follows the OpenDisplay MONO format: 1 bit per pixel, most
/// significant bit first, **0 for black and 1 for white**, rows top to
/// bottom, each row padded to a whole byte with 0 bits. A frame for a panel
/// is the logical image rotated clockwise by the panel's rotation and then
/// packed at the panel's native size.
public struct MonoBitmap: Sendable, Hashable {
    public let width: Int
    public let height: Int
    /// Row-major, top row first; `true` is black.
    public private(set) var black: [Bool]

    /// A white bitmap.
    public init(width: Int, height: Int) {
        precondition(width >= 0 && height >= 0, "negative bitmap size")
        self.width = width
        self.height = height
        black = Array(repeating: false, count: width * height)
    }

    /// A bitmap from row-major pixels, `true` for black.
    public init(width: Int, height: Int, black: [Bool]) {
        precondition(width >= 0 && height >= 0, "negative bitmap size")
        precondition(black.count == width * height, "pixel count does not match the size")
        self.width = width
        self.height = height
        self.black = black
    }

    /// Thresholds 8-bit grayscale (0 black, 255 white): a pixel darker than
    /// `threshold` is black. `bytesPerRow` may include padding.
    public init(gray: [UInt8], width: Int, height: Int, bytesPerRow: Int? = nil, threshold: UInt8 = 128) {
        let stride = bytesPerRow ?? width
        precondition(stride >= width && gray.count >= stride * height, "gray buffer too small")
        var pixels = [Bool](repeating: false, count: width * height)
        for y in 0..<height {
            let row = y * stride
            for x in 0..<width where gray[row + x] < threshold {
                pixels[y * width + x] = true
            }
        }
        self.init(width: width, height: height, black: pixels)
    }

    public subscript(x x: Int, y y: Int) -> Bool {
        get { black[y * width + x] }
        set { black[y * width + x] = newValue }
    }

    /// Bytes in one packed row: `ceil(width / 8)`.
    public var bytesPerPackedRow: Int { (width + 7) / 8 }

    /// The image turned clockwise by `rotation`. For 90 and 270 the width
    /// and height swap.
    public func rotated(_ rotation: PanelRotation) -> MonoBitmap {
        switch rotation {
        case .r0:
            return self
        case .r180:
            return MonoBitmap(width: width, height: height, black: black.reversed())
        case .r90, .r270:
            // Clockwise 90: the old left column, read bottom to top, becomes
            // the new top row. New (x, y) comes from old (y, H - 1 - x).
            // Clockwise 270 (counter-clockwise 90): new (x, y) comes from
            // old (W - 1 - y, x).
            let newWidth = height, newHeight = width
            var pixels = [Bool](repeating: false, count: width * height)
            for y in 0..<newHeight {
                for x in 0..<newWidth {
                    let source = rotation == .r90
                        ? (y) + (height - 1 - x) * width
                        : (width - 1 - y) + x * width
                    pixels[y * newWidth + x] = black[source]
                }
            }
            return MonoBitmap(width: newWidth, height: newHeight, black: pixels)
        }
    }

    /// MONO bytes: 1 bit per pixel, MSB first, 0 black and 1 white, rows
    /// padded to whole bytes with 0 bits.
    public func packed() -> Data {
        let rowBytes = bytesPerPackedRow
        var bytes = [UInt8](repeating: 0, count: rowBytes * height)
        for y in 0..<height {
            let rowStart = y * width
            for x in 0..<width where !black[rowStart + x] {
                bytes[y * rowBytes + (x >> 3)] |= 0x80 >> UInt8(x & 7)
            }
        }
        return Data(bytes)
    }

    /// The frame for a panel: this logical image rotated clockwise by
    /// `rotation`, then packed. Draw the logical image at
    /// `rotation.logicalSize(nativeWidth:nativeHeight:)`.
    public func frame(rotation: PanelRotation) -> Data {
        rotated(rotation).packed()
    }

    /// Unpacks MONO bytes (0 black, 1 white) into a bitmap; padding bits are ignored.
    public init(packed: Data, width: Int, height: Int) {
        let rowBytes = (width + 7) / 8
        precondition(packed.count >= rowBytes * height, "packed data too short")
        let bytes = [UInt8](packed)
        var pixels = [Bool](repeating: false, count: width * height)
        for y in 0..<height {
            for x in 0..<width {
                let bit = bytes[y * rowBytes + (x >> 3)] & (0x80 >> UInt8(x & 7))
                pixels[y * width + x] = bit == 0
            }
        }
        self.init(width: width, height: height, black: pixels)
    }

    /// Number of black pixels.
    public var blackCount: Int { black.reduce(0) { $0 + ($1 ? 1 : 0) } }

    /// A stable SHA-256 of the size and the packed pixels, in lowercase hex.
    /// The same image gives the same hash in every process and on every Mac.
    public var contentHash: String {
        var hasher = SHA256()
        var header = "mono:\(width)x\(height):"
        header.withUTF8 { hasher.update(bufferPointer: UnsafeRawBufferPointer($0)) }
        hasher.update(data: packed())
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

// MARK: - PBM

extension MonoBitmap {
    public enum PBMError: Error, Equatable {
        case notP4
        case badHeader
        case truncated
    }

    /// Reads a binary PBM (P4). In PBM **1 is black**, the opposite of MONO.
    /// Header comments (`#`) are skipped.
    public init(pbm data: Data) throws {
        let bytes = [UInt8](data)
        var index = 0

        func skipSpaceAndComments() {
            while index < bytes.count {
                if bytes[index] == UInt8(ascii: "#") {
                    while index < bytes.count, bytes[index] != UInt8(ascii: "\n") { index += 1 }
                } else if [9, 10, 13, 32].contains(bytes[index]) {
                    index += 1
                } else {
                    return
                }
            }
        }

        func readInt() throws -> Int {
            skipSpaceAndComments()
            var value = 0, digits = 0
            while index < bytes.count, (48...57).contains(bytes[index]) {
                value = value * 10 + Int(bytes[index] - 48)
                digits += 1
                index += 1
            }
            guard digits > 0 else { throw PBMError.badHeader }
            return value
        }

        guard bytes.count >= 2, bytes[0] == UInt8(ascii: "P"), bytes[1] == UInt8(ascii: "4") else {
            throw PBMError.notP4
        }
        index = 2
        let width = try readInt()
        let height = try readInt()
        // Exactly one whitespace byte separates the header from the raster.
        guard index < bytes.count else { throw PBMError.truncated }
        index += 1

        let rowBytes = (width + 7) / 8
        guard bytes.count - index >= rowBytes * height else { throw PBMError.truncated }
        var pixels = [Bool](repeating: false, count: width * height)
        for y in 0..<height {
            for x in 0..<width {
                let bit = bytes[index + y * rowBytes + (x >> 3)] & (0x80 >> UInt8(x & 7))
                pixels[y * width + x] = bit != 0
            }
        }
        self.init(width: width, height: height, black: pixels)
    }

    /// Writes a binary PBM (P4), with 1 for black.
    public func pbmData() -> Data {
        var data = Data("P4\n\(width) \(height)\n".utf8)
        let rowBytes = bytesPerPackedRow
        var raster = [UInt8](repeating: 0, count: rowBytes * height)
        for y in 0..<height {
            for x in 0..<width where black[y * width + x] {
                raster[y * rowBytes + (x >> 3)] |= 0x80 >> UInt8(x & 7)
            }
        }
        data.append(contentsOf: raster)
        return data
    }
}
