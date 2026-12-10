import CZlib
import Foundation

// MONO frames and mode-0 upload payloads, from Firmware_Unified
// shared/protocol/opendisplay_protocol.h (CMD_DIRECT_WRITE_START/DATA/END,
// rules 11.2 (8)-(10) and the compression extension of 11.1) at
// 72568c570813e67022e0bcc7d2791eac149cd5a4. The golden vectors in
// helper/Fixtures/opendisplay pin the bytes.

/// The writes of one mode-0 upload: START, the DATA chunks, then END.
/// `ODUploader` sends them one at a time and waits for each reply.
public struct ODUpload: Hashable, Sendable {
    public let start: ODCommand
    public let chunks: [ODCommand]
    public let end: ODCommand
    /// The MONO frame this upload carries, uncompressed.
    public let frameByteCount: Int
    /// True when START carries `uncompressed_size` and the bytes are a zlib stream.
    public let isCompressed: Bool

    /// Every command in order.
    public var commands: [ODCommand] { [start] + chunks + [end] }

    /// Every characteristic value in order.
    public var writes: [Data] { commands.map(\.encoded) }
}

public enum ODFrameEncoder {
    /// The largest DATA payload on BLE (rule 11.2 (10)).
    public static let maxDataChunk = 230
    /// The largest START frame, opcode included (`@limits` of CMD_DIRECT_WRITE_START):
    /// a compressed START carries `200 - 2 - 4 = 194` zlib bytes.
    public static let maxStartFrame = 200
    /// zlib window for OpenDisplay: 2^9 = 512 bytes.
    public static let windowBits: Int32 = 9
    /// py-opendisplay's deflate settings, which the golden vectors use.
    public static let deflateLevel: Int32 = 6
    public static let deflateMemLevel: Int32 = 8

    public enum EncodeError: Error, Equatable {
        /// Limits v1 sends MONO frames only (rule 11.2 (8): refuse, never guess).
        case unsupportedColorScheme(UInt8)
        /// The frame layout (bytes 33-41) is not linear; v1 does not implement 11.5.
        case unsupportedFrameLayout
        /// Bytes 42-45 of the display packet are not zero (rule 11.2 (8)).
        case reservedBytesSet
        /// A panel size of zero.
        case emptyPanel
        /// The bitmap is not the display's logical size.
        case sizeMismatch(expected: [Int], got: [Int])
        case badChunkSize(Int)
        case frameTooLarge(Int)
        case zlib(call: String, status: Int32)
    }

    /// Checks that Limits can send a frame to this display.
    public static func validate(_ display: ODDisplayConfig) throws {
        guard display.colorScheme == ODDisplayConfig.monoColorScheme else {
            throw EncodeError.unsupportedColorScheme(display.colorScheme)
        }
        guard display.reservedIsZero else { throw EncodeError.reservedBytesSet }
        guard display.hasLinearFrameLayout else { throw EncodeError.unsupportedFrameLayout }
        guard display.pixelWidth > 0, display.pixelHeight > 0 else { throw EncodeError.emptyPanel }
    }

    /// The MONO frame for a display: the logical bitmap rotated clockwise by
    /// the display's rotation, then packed at the native size (rule 11.2 (9)).
    public static func frame(for bitmap: MonoBitmap, display: ODDisplayConfig) throws -> Data {
        try validate(display)
        let logical = display.logicalSize
        guard bitmap.width == logical.width, bitmap.height == logical.height else {
            throw EncodeError.sizeMismatch(expected: [logical.width, logical.height], got: [bitmap.width, bitmap.height])
        }
        let frame = bitmap.frame(rotation: display.rotation)
        assert(frame.count == display.monoFrameByteCount)
        return frame
    }

    /// The upload for a bitmap. It compresses when the display inflates zlib
    /// (`transmission_modes` bit 0 or 1), `allowCompression` is true, and the
    /// stream is smaller than the frame. `chunkSize` is at most 230; a stack
    /// with a smaller MTU passes `MTU - 5`.
    public static func upload(
        for bitmap: MonoBitmap,
        display: ODDisplayConfig,
        allowCompression: Bool = true,
        chunkSize: Int = maxDataChunk,
        refresh: ODRefreshMode = .full
    ) throws -> ODUpload {
        let frame = try frame(for: bitmap, display: display)
        if allowCompression, display.supportsZlib {
            let stream = try deflate(frame)
            if stream.count < frame.count {
                return try compressedUpload(stream: stream, uncompressedSize: frame.count, chunkSize: chunkSize, refresh: refresh)
            }
        }
        return try uncompressedUpload(frame: frame, chunkSize: chunkSize, refresh: refresh)
    }

    /// `00 70`, then the frame in DATA chunks, then `00 72 <refresh>`.
    public static func uncompressedUpload(frame: Data, chunkSize: Int = maxDataChunk, refresh: ODRefreshMode = .full) throws -> ODUpload {
        try checkChunkSize(chunkSize)
        return ODUpload(
            start: .directWriteStart(compressed: nil),
            chunks: split(frame, size: chunkSize).map { .directWriteData($0) },
            end: .directWriteEnd(refresh),
            frameByteCount: frame.count,
            isCompressed: false)
    }

    /// `00 70 <uncompressed_size:4 LE> <first zlib bytes>`, so that START is
    /// at most 200 bytes, then the rest of the stream in DATA chunks, then END.
    public static func compressedUpload(
        stream: Data, uncompressedSize: Int, chunkSize: Int = maxDataChunk, refresh: ODRefreshMode = .full
    ) throws -> ODUpload {
        try checkChunkSize(chunkSize)
        guard let size = UInt32(exactly: uncompressedSize) else { throw EncodeError.frameTooLarge(uncompressedSize) }
        let inlineCount = min(stream.count, maxStartFrame - 2 - 4)
        let inline = stream.prefix(inlineCount)
        let rest = stream.dropFirst(inlineCount)
        return ODUpload(
            start: .directWriteStart(compressed: .init(uncompressedSize: size, inline: Data(inline))),
            chunks: split(Data(rest), size: chunkSize).map { .directWriteData($0) },
            end: .directWriteEnd(refresh),
            frameByteCount: uncompressedSize,
            isCompressed: true)
    }

    private static func checkChunkSize(_ size: Int) throws {
        guard (1...maxDataChunk).contains(size) else { throw EncodeError.badChunkSize(size) }
    }

    private static func split(_ data: Data, size: Int) -> [Data] {
        let bytes = [UInt8](data)
        return stride(from: 0, to: bytes.count, by: size).map { Data(bytes[$0..<min($0 + size, bytes.count)]) }
    }

    // MARK: - zlib

    /// RFC 1950 zlib with a 512-byte window (`deflateInit2(level 6, Z_DEFLATED,
    /// 9, 8, Z_DEFAULT_STRATEGY)`), as py-opendisplay writes it.
    public static func deflate(_ data: Data, level: Int32 = deflateLevel) throws -> Data {
        var stream = z_stream()
        var status = czlib_deflateInit2(&stream, level, Z_DEFLATED, windowBits, deflateMemLevel, Z_DEFAULT_STRATEGY)
        guard status == Z_OK else { throw EncodeError.zlib(call: "deflateInit2", status: status) }
        defer { deflateEnd(&stream) }

        var input = [UInt8](data)
        var output = [UInt8](repeating: 0, count: Int(deflateBound(&stream, uLong(input.count))) + 16)
        let produced: Int = input.withUnsafeMutableBufferPointer { inBuffer in
            output.withUnsafeMutableBufferPointer { outBuffer in
                stream.next_in = inBuffer.baseAddress
                stream.avail_in = uInt(inBuffer.count)
                stream.next_out = outBuffer.baseAddress
                stream.avail_out = uInt(outBuffer.count)
                status = CZlib.deflate(&stream, Z_FINISH)
                return outBuffer.count - Int(stream.avail_out)
            }
        }
        guard status == Z_STREAM_END else { throw EncodeError.zlib(call: "deflate", status: status) }
        return Data(output.prefix(produced))
    }

    /// Inflates a zlib stream with a 512-byte window, as a display does.
    /// `expectedSize` bounds the output.
    public static func inflate(_ data: Data, expectedSize: Int) throws -> Data {
        var stream = z_stream()
        var status = czlib_inflateInit2(&stream, windowBits)
        guard status == Z_OK else { throw EncodeError.zlib(call: "inflateInit2", status: status) }
        defer { inflateEnd(&stream) }

        var input = [UInt8](data)
        // One spare byte, so a stream longer than expected shows up as a size mismatch.
        var output = [UInt8](repeating: 0, count: expectedSize + 1)
        let produced: Int = input.withUnsafeMutableBufferPointer { inBuffer in
            output.withUnsafeMutableBufferPointer { outBuffer in
                stream.next_in = inBuffer.baseAddress
                stream.avail_in = uInt(inBuffer.count)
                stream.next_out = outBuffer.baseAddress
                stream.avail_out = uInt(outBuffer.count)
                status = CZlib.inflate(&stream, Z_FINISH)
                return outBuffer.count - Int(stream.avail_out)
            }
        }
        guard status == Z_STREAM_END else { throw EncodeError.zlib(call: "inflate", status: status) }
        return Data(output.prefix(produced))
    }
}
