import CZlib
import Testing

/// OpenDisplay devices inflate frames with a 512-byte window, so the helper
/// must deflate with windowBits 9. These tests check that deflateInit2 is
/// reachable through CZlib and that such a stream inflates again.
@Suite("CZlib")
struct CZlibTests {
    @Test("deflateInit2 with windowBits 9 round-trips through inflate")
    func windowBits9RoundTrip() throws {
        let frame = Self.sampleFrame()
        let compressed = try Self.compress(frame, windowBits: 9)

        // zlib header: CM 8 is deflate, and CINFO 1 is a 2^(1 + 8) = 512-byte window.
        try #require(compressed.count > 2)
        #expect(compressed[0] == 0x18)
        #expect((UInt16(compressed[0]) << 8 | UInt16(compressed[1])) % 31 == 0)
        #expect(compressed.count < frame.count)

        let restored = try Self.decompress(compressed, windowBits: 9, capacity: frame.count)
        #expect(restored == frame)
    }

    @Test("A stream with the default 32 KB window does not inflate with a 512-byte window")
    func defaultWindowNeedsLargerInflateWindow() throws {
        let frame = Self.sampleFrame()
        let compressed = try Self.compress(frame, windowBits: 15)
        #expect(compressed.first == 0x78)

        do {
            _ = try Self.decompress(compressed, windowBits: 9, capacity: frame.count)
            Issue.record("inflate with a 512-byte window accepted a stream that needs 32 KB")
        } catch let failure as ZlibFailure {
            #expect(failure.call == "inflate")
            #expect(failure.status == Z_DATA_ERROR)
        }
    }

    // MARK: - Helpers

    struct ZlibFailure: Error {
        let call: String
        let status: Int32
    }

    /// A 400×300 MONO frame (1 bit per pixel, 0 is black): a white page with
    /// a black header bar, a repeated text-like pattern and a noisy band.
    static func sampleFrame() -> [UInt8] {
        let bytesPerRow = 400 / 8
        let rows = 300
        var frame = [UInt8](repeating: 0xFF, count: bytesPerRow * rows)
        var seed: UInt32 = 0x2446
        for row in 0..<rows {
            for column in 0..<bytesPerRow {
                let index = row * bytesPerRow + column
                switch row {
                case 0..<24:
                    frame[index] = 0x00
                case 40..<200 where row % 20 < 12:
                    frame[index] = UInt8(truncatingIfNeeded: (column * 37) ^ (row % 20) * 11) | 0x11
                case 220..<240:
                    seed = seed &* 1_103_515_245 &+ 12_345
                    frame[index] = UInt8(truncatingIfNeeded: seed >> 16)
                default:
                    break
                }
            }
        }
        return frame
    }

    static func compress(_ input: [UInt8], windowBits: Int32) throws -> [UInt8] {
        var stream = z_stream()
        let initStatus = czlib_deflateInit2(
            &stream, Z_BEST_COMPRESSION, Z_DEFLATED, windowBits, 8, Z_DEFAULT_STRATEGY
        )
        guard initStatus == Z_OK else {
            throw ZlibFailure(call: "deflateInit2", status: initStatus)
        }
        defer { deflateEnd(&stream) }

        var input = input
        var output = [UInt8](repeating: 0, count: Int(deflateBound(&stream, uLong(input.count))))
        let status = input.withUnsafeMutableBufferPointer { source in
            output.withUnsafeMutableBufferPointer { destination in
                stream.next_in = source.baseAddress
                stream.avail_in = uInt(source.count)
                stream.next_out = destination.baseAddress
                stream.avail_out = uInt(destination.count)
                return deflate(&stream, Z_FINISH)
            }
        }
        guard status == Z_STREAM_END else {
            throw ZlibFailure(call: "deflate", status: status)
        }
        return Array(output.prefix(Int(stream.total_out)))
    }

    static func decompress(_ input: [UInt8], windowBits: Int32, capacity: Int) throws -> [UInt8] {
        var stream = z_stream()
        let initStatus = czlib_inflateInit2(&stream, windowBits)
        guard initStatus == Z_OK else {
            throw ZlibFailure(call: "inflateInit2", status: initStatus)
        }
        defer { inflateEnd(&stream) }

        var input = input
        var output = [UInt8](repeating: 0, count: capacity)
        let status = input.withUnsafeMutableBufferPointer { source in
            output.withUnsafeMutableBufferPointer { destination in
                stream.next_in = source.baseAddress
                stream.avail_in = uInt(source.count)
                stream.next_out = destination.baseAddress
                stream.avail_out = uInt(destination.count)
                return inflate(&stream, Z_FINISH)
            }
        }
        guard status == Z_STREAM_END else {
            throw ZlibFailure(call: "inflate", status: status)
        }
        return Array(output.prefix(Int(stream.total_out)))
    }
}
