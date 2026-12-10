import Foundation
import Testing
@testable import LimitsCore

/// ODCommand, ODReply, ODConfig and ODFrameEncoder against the golden vectors
/// in helper/Fixtures/opendisplay (py-opendisplay 8.13.1, Firmware_Unified
/// 72568c5). See that folder's README for what each file holds.
@Suite("OpenDisplay")
struct OpenDisplayTests {
    // MARK: Fixture helpers

    static func data(hex: String) -> Data {
        var bytes: [UInt8] = []
        var index = hex.startIndex
        while index < hex.endIndex {
            let next = hex.index(index, offsetBy: 2)
            bytes.append(UInt8(hex[index..<next], radix: 16)!)
            index = next
        }
        return Data(bytes)
    }

    static func hex(_ data: Data) -> String { data.map { String(format: "%02x", $0) }.joined() }

    static func fixture(_ path: String) throws -> Data {
        try Data(contentsOf: fixtureURL("opendisplay/" + path))
    }

    static func json(_ path: String) throws -> [String: Any] {
        try #require(JSONSerialization.jsonObject(with: fixture(path)) as? [String: Any])
    }

    /// A transcript's host writes (`>`) and display notifications (`<`), in order.
    static func transcript(_ path: String) throws -> [(write: Bool, bytes: Data)] {
        let text = try #require(String(data: fixture(path), encoding: .utf8))
        return text.split(separator: "\n").map { line in
            (line.hasPrefix(">"), data(hex: String(line.dropFirst(2))))
        }
    }

    static func display(payloadHex: String) -> ODDisplayConfig {
        ODDisplayConfig(payload: data(hex: payloadHex))
    }

    static let configs = ["crowpanel-42", "od-426-mono-kit"]
    static let panels = [(400, 300, "crowpanel-42"), (800, 480, "od-426-mono-kit")]

    // MARK: Commands

    @Test("Commands are a 2-byte big-endian opcode plus payload")
    func commandEncoding() {
        #expect(Self.hex(ODCommand.configRead.encoded) == "0040")
        #expect(Self.hex(ODCommand.firmwareVersion.encoded) == "0043")
        #expect(Self.hex(ODCommand.readIdent.encoded) == "0046")
        #expect(Self.hex(ODCommand.directWriteStart(compressed: nil).encoded) == "0070")
        #expect(Self.hex(ODCommand.directWriteData(Data([1, 2, 3])).encoded) == "0071010203")
        #expect(Self.hex(ODCommand.directWriteEnd(.full).encoded) == "007200")
        #expect(Self.hex(ODCommand.directWriteEnd(.fast).encoded) == "007201")
        let start = ODCommand.directWriteStart(compressed: .init(uncompressedSize: 15000, inline: Data([0x18, 0x95])))
        #expect(Self.hex(start.encoded) == "0070983a00001895")
    }

    @Test("Commands decode back from their bytes")
    func commandDecoding() throws {
        let commands: [ODCommand] = [
            .configRead, .firmwareVersion, .readIdent,
            .directWriteStart(compressed: nil),
            .directWriteStart(compressed: .init(uncompressedSize: 48000, inline: Data([0x18, 0x95, 0xED]))),
            .directWriteData(Data([0xAA, 0x55])),
            .directWriteEnd(.full), .directWriteEnd(.fast),
        ]
        for command in commands {
            #expect(try ODCommand(decoding: command.encoded) == command)
        }
        // A bare 00 72 means a full refresh (rule 11.1 (7)).
        #expect(try ODCommand(decoding: Data([0x00, 0x72])) == .directWriteEnd(.full))
        #expect(throws: ODCommand.DecodeError.badStartPayload(2)) {
            try ODCommand(decoding: Data([0x00, 0x70, 0x01, 0x02]))
        }
        #expect(throws: ODCommand.DecodeError.tooShort) { try ODCommand(decoding: Data([0x00])) }
        #expect(throws: ODCommand.DecodeError.unknownOpcode(0x0099)) {
            try ODCommand(decoding: Data([0x00, 0x99]))
        }
    }

    // MARK: Replies

    @Test("Replies decode as ACK or as a refusal, including claim mode and claimed")
    func replyDecoding() throws {
        func reply(_ hex: String) throws -> ODReply { try ODReply(decoding: Self.data(hex: hex)) }

        #expect(try reply("0070").acknowledges(.directWriteStart))
        #expect(try reply("0073").echo == ODEcho.refreshSucceeded)
        #expect(try reply("0074").echo == ODEcho.refreshTimedOut)
        #expect(try !reply("0071").acknowledges(.directWriteStart))
        #expect(try reply("0046aabb").data == Data([0xAA, 0xBB]))

        let cases: [(String, ODRefusal)] = [
            ("ff70", .refused),
            ("ff7c", .refused),
            ("ff400000", .noConfig),
            ("ff700800", .needsConfigUpdate),
            ("ff700900", .panelBusy),
            ("ff410200", .configReadOnly),
            ("ff420200", .configReadOnly),
            ("ff71fe", .frameTooLong),
            ("ff70fd", .claimMode),
            ("0070fe", .claimed),
            ("fe70", .claimed),
            ("ff7205", .other(code: 0x05, data: Data([0x05]))),
        ]
        for (hex, refusal) in cases {
            let decoded = try reply(hex)
            #expect(decoded.refusal == refusal, "\(hex)")
            #expect(!decoded.isAck, "\(hex)")
        }
        #expect(ODRefusal.claimMode.isSecurityRefusal)
        #expect(ODRefusal.claimed.isSecurityRefusal)
        #expect(!ODRefusal.panelBusy.isSecurityRefusal)

        #expect(throws: ODReply.DecodeError.tooShort(Data([0x00]))) { try reply("00") }
        #expect(throws: ODReply.DecodeError.unknownStatus(0x01)) { try reply("0170") }
    }

    // MARK: Config

    @Test("CRC-16/CCITT-FALSE check value")
    func crcCheckValue() {
        #expect(ODCRC16.ccittFalse(Array("123456789".utf8)) == 0x29B1)
    }

    @Test("Config reads reassemble and parse like py-opendisplay", arguments: configs)
    func configVector(name: String) throws {
        let vector = try Self.json("config/\(name).json")
        #expect(vector["request_hex"] as? String == Self.hex(ODCommand.configRead.encoded))

        let notifications = try #require(vector["notifications_hex"] as? [String]).map(Self.data(hex:))
        let repeated = try #require(vector["notifications_with_repeat_hex"] as? [String]).map(Self.data(hex:))
        let expected = Self.data(hex: try #require(vector["config_hex"] as? String))
        #expect(notifications.allSatisfy { $0.count <= 100 })
        #expect(try ODConfigReader.reassemble(notifications) == expected)
        #expect(try ODConfigReader.reassemble(repeated) == expected)
        #expect(expected.count == vector["config_length"] as? Int)

        let config = try ODConfig(notifications: repeated)
        #expect(Int(config.version) == vector["config_version"] as? Int)
        #expect(String(format: "0x%04x", config.storedCRC) == vector["crc16"] as? String)
        #expect(config.crcMatches)
        // The negative check: forgetting to zero the length field.
        let bytes = [UInt8](expected)
        let unzeroed = ODCRC16.ccittFalse(bytes[0..<(bytes.count - 2)])
        #expect(String(format: "0x%04x", unzeroed) == vector["crc16_if_length_field_not_zeroed"] as? String)

        let packets = try #require(vector["packets"] as? [[String: Any]])
        #expect(config.packets.count == packets.count)
        for (parsed, want) in zip(config.packets, packets) {
            #expect(parsed.offset == want["offset"] as? Int)
            #expect(Int(parsed.number) == want["number"] as? Int)
            #expect(String(format: "0x%02x", parsed.type) == want["type"] as? String)
            #expect(parsed.headerLength == want["header_length"] as? Int)
            #expect(parsed.payload.count == want["payload_length"] as? Int)
        }
        let displayPacket = try #require(config.packets.first { $0.type == 0x20 })
        #expect(displayPacket.offset == vector["display_packet_offset"] as? Int)
        #expect(Self.hex(displayPacket.payload) == vector["display_payload_hex"] as? String)

        let want = try #require(vector["display"] as? [String: Any])
        let d = config.display
        let fields: [(String, Int)] = [
            ("instance_number", Int(d.instanceNumber)), ("display_technology", Int(d.displayTechnology)),
            ("panel_ic_type", Int(d.panelICType)), ("pixel_width", Int(d.pixelWidth)),
            ("pixel_height", Int(d.pixelHeight)), ("active_width_mm", Int(d.activeWidthMM)),
            ("active_height_mm", Int(d.activeHeightMM)), ("tag_type", Int(d.tagType)),
            ("rotation", Int(d.rotationIndex)), ("reset_pin", Int(d.resetPin)), ("busy_pin", Int(d.busyPin)),
            ("dc_pin", Int(d.dcPin)), ("cs_pin", Int(d.csPin)), ("data_pin", Int(d.dataPin)),
            ("partial_update_support", Int(d.partialUpdateSupport)), ("color_scheme", Int(d.colorScheme)),
            ("transmission_modes", Int(d.transmissionModes)), ("clk_pin", Int(d.clkPin)),
            ("full_update_mC", Int(d.fullUpdateMC)), ("frame_split", Int(d.frameSplit)),
            ("frame_scan", Int(d.frameScan)), ("part_width", Int(d.partWidth)),
            ("part_stride", Int(d.partStride)), ("plane_invert", Int(d.planeInvert)),
            ("pixel_pack", Int(d.pixelPack)), ("row_order", Int(d.rowOrder)),
        ]
        for (key, value) in fields {
            #expect(want[key] as? Int == value, "\(name) \(key)")
        }
        #expect(Self.hex(d.reservedPins) == want["reserved_pins"] as? String)
        #expect(Self.hex(d.reserved) == want["reserved"] as? String)
        #expect(d.supportsZlib)
        #expect(d.hasLinearFrameLayout && d.reservedIsZero)
        #expect(throws: Never.self) { try ODFrameEncoder.validate(d) }
    }

    @Test("A config reader reports no config, gaps and stray frames")
    func configReaderErrors() throws {
        #expect(throws: ODConfigReader.ReadError.noConfig) {
            try ODConfigReader.reassemble([Self.data(hex: "ff400000")])
        }
        // 2.x firmware: an ACK whose total is 0.
        #expect(throws: ODConfigReader.ReadError.noConfig) {
            try ODConfigReader.reassemble([Self.data(hex: "004000000000")])
        }
        #expect(throws: ODConfigReader.ReadError.refused(.claimMode)) {
            try ODConfigReader.reassemble([Self.data(hex: "ff40fd")])
        }
        #expect(throws: ODConfigReader.ReadError.unexpectedChunk(expected: 1, got: 2)) {
            try ODConfigReader.reassemble([Self.data(hex: "0040000008000102"), Self.data(hex: "00400200aabb")])
        }
        #expect(throws: ODConfigReader.ReadError.incomplete(received: 2, total: 8)) {
            try ODConfigReader.reassemble([Self.data(hex: "0040000008000102")])
        }
        #expect(throws: ODConfigReader.ReadError.notAConfigChunk(Self.data(hex: "0070"))) {
            try ODConfigReader.reassemble([Self.data(hex: "0070")])
        }
    }

    @Test("A config without the required packets is refused")
    func configMissingPacket() throws {
        let vector = try Self.json("config/crowpanel-42.json")
        var bytes = [UInt8](Self.data(hex: try #require(vector["config_hex"] as? String)))
        bytes[4] = 0x21 // the 0x01 packet at offset 3 becomes a 0x21, also 22 bytes
        #expect(throws: ODConfig.ParseError.missingPacket(0x01)) { try ODConfig(parsing: Data(bytes)) }
    }

    @Test("A CRC mismatch is reported, not fatal")
    func crcMismatchNotFatal() throws {
        let vector = try Self.json("config/crowpanel-42.json")
        var bytes = [UInt8](Self.data(hex: try #require(vector["config_hex"] as? String)))
        bytes[bytes.count - 1] ^= 0xFF
        let config = try ODConfig(parsing: Data(bytes))
        #expect(!config.crcMatches)
        #expect(config.display.pixelWidth == 400)
    }

    // MARK: Frames

    @Test("MONO frames match the vectors for every panel and rotation")
    func frameVectors() throws {
        let manifest = try Self.json("manifest.json")
        let frames = try #require(manifest["frames"] as? [[String: Any]])
        #expect(frames.count == 8)
        for entry in frames {
            let file = try #require(entry["file"] as? String)
            let display = Self.display(payloadHex: try #require(entry["display_payload_hex"] as? String))
            #expect(Int(display.rotationIndex) == entry["rotation"] as? Int)
            let source = try MonoBitmap(pbm: Self.fixture(try #require(entry["source"] as? String)))
            let frame = try ODFrameEncoder.frame(for: source, display: display)
            #expect(frame == (try Self.fixture(file)), "\(file)")
            #expect(frame.count == display.monoFrameByteCount)
        }
    }

    @Test("The encoder refuses displays and bitmaps it cannot serve")
    func frameRefusals() throws {
        let base = Self.display(payloadHex: "0001020090012c0154003f00000000ffffffffff010001ffffffffffffffff000000000000000000000000000000")
        let bitmap = MonoBitmap(width: 400, height: 300)

        var color = base
        color.colorScheme = 1
        #expect(throws: ODFrameEncoder.EncodeError.unsupportedColorScheme(1)) {
            try ODFrameEncoder.frame(for: bitmap, display: color)
        }
        var reserved = base
        reserved.reserved = Data([0, 0, 1, 0])
        #expect(throws: ODFrameEncoder.EncodeError.reservedBytesSet) {
            try ODFrameEncoder.frame(for: bitmap, display: reserved)
        }
        var layout = base
        layout.rowOrder = 1
        #expect(throws: ODFrameEncoder.EncodeError.unsupportedFrameLayout) {
            try ODFrameEncoder.frame(for: bitmap, display: layout)
        }
        var rotated = base
        rotated.rotationIndex = 1
        #expect(throws: ODFrameEncoder.EncodeError.sizeMismatch(expected: [300, 400], got: [400, 300])) {
            try ODFrameEncoder.frame(for: bitmap, display: rotated)
        }
    }

    // MARK: Uploads

    @Test("Uncompressed uploads match the transcripts byte for byte", arguments: panels)
    func uncompressedUpload(width: Int, height: Int, device: String) throws {
        let config = try ODConfig(notifications: try #require(
            Self.json("config/\(device).json")["notifications_hex"] as? [String]).map(Self.data(hex:)))
        let card = try MonoBitmap(pbm: Self.fixture("images/testcard-\(width)x\(height).pbm"))
        let upload = try ODFrameEncoder.upload(for: card, display: config.display, allowCompression: false)
        #expect(!upload.isCompressed)
        #expect(upload.chunks.count == (width * height / 8 + 229) / 230)

        let lines = try Self.transcript("uploads/testcard-\(width)x\(height)-uncompressed.txt")
        let writes = lines.filter(\.write).map(\.bytes)
        #expect(upload.writes == writes)

        // Each write is acknowledged with its own echo; END also brings 0x73.
        let replies = try lines.filter { !$0.write }.map { try ODReply(decoding: $0.bytes) }
        let allAcks = replies.allSatisfy { $0.isAck }
        #expect(allAcks)
        #expect(Array(replies.map(\.echo).suffix(2)) == [ODOpcode.directWriteEnd.echo, ODEcho.refreshSucceeded])
    }

    @Test("Compressed uploads frame the zlib stream like the transcripts", arguments: panels)
    func compressedFraming(width: Int, height: Int, device: String) throws {
        let stream = try Self.fixture("uploads/testcard-\(width)x\(height).zlib")
        let upload = try ODFrameEncoder.compressedUpload(stream: stream, uncompressedSize: width * height / 8)
        let writes = try Self.transcript("uploads/testcard-\(width)x\(height)-zlib9.txt").filter(\.write).map(\.bytes)
        #expect(upload.writes == writes)
        #expect(upload.writes[0].count == 200)
        #expect(upload.isCompressed)
    }

    @Test("Deflate with windowBits 9 matches the vector stream and inflates to the frame", arguments: panels)
    func zlibStream(width: Int, height: Int, device: String) throws {
        let frame = try Self.fixture("frames/testcard-\(width)x\(height)-r0.bin")
        let vector = try Self.fixture("uploads/testcard-\(width)x\(height).zlib")

        let stream = try ODFrameEncoder.deflate(frame)
        #expect(Array(stream.prefix(2)) == [0x18, 0x95])
        #expect(try ODFrameEncoder.inflate(stream, expectedSize: frame.count) == frame)
        #expect(try ODFrameEncoder.inflate(vector, expectedSize: frame.count) == frame)
        // Same system libz and parameters as the generator, so the bytes match too.
        #expect(stream == vector)

        // End to end: the bitmap, the device's config, compression allowed.
        let config = try ODConfig(notifications: try #require(
            Self.json("config/\(device).json")["notifications_hex"] as? [String]).map(Self.data(hex:)))
        let card = try MonoBitmap(pbm: Self.fixture("images/testcard-\(width)x\(height).pbm"))
        let upload = try ODFrameEncoder.upload(for: card, display: config.display)
        let writes = try Self.transcript("uploads/testcard-\(width)x\(height)-zlib9.txt").filter(\.write).map(\.bytes)
        #expect(upload.isCompressed)
        #expect(upload.writes == writes)
    }

    @Test("A display without zlib gets an uncompressed upload")
    func noZlibWithoutTransmissionBit() throws {
        var display = Self.display(payloadHex: "0001020090012c0154003f00000000ffffffffff010001ffffffffffffffff000000000000000000000000000000")
        display.transmissionModes = 0x08
        #expect(!display.supportsZlib)
        let card = try MonoBitmap(pbm: Self.fixture("images/testcard-400x300.pbm"))
        let upload = try ODFrameEncoder.upload(for: card, display: display)
        #expect(!upload.isCompressed)
        #expect(upload.start == .directWriteStart(compressed: nil))
        display.transmissionModes = 0x02 // the deprecated alias still counts
        #expect(display.supportsZlib)
    }

    @Test("A smaller chunk limit splits the same bytes")
    func smallerChunks() throws {
        let frame = try Self.fixture("frames/testcard-400x300-r0.bin")
        let upload = try ODFrameEncoder.uncompressedUpload(frame: frame, chunkSize: 180)
        let payloads = upload.chunks.map { command -> Data in
            guard case .directWriteData(let bytes) = command else { return Data() }
            return bytes
        }
        #expect(payloads.allSatisfy { $0.count <= 180 })
        #expect(payloads.count == 84)
        #expect(payloads.reduce(Data(), +) == frame)
        #expect(throws: ODFrameEncoder.EncodeError.badChunkSize(231)) {
            try ODFrameEncoder.uncompressedUpload(frame: frame, chunkSize: 231)
        }
        #expect(throws: ODFrameEncoder.EncodeError.badChunkSize(0)) {
            try ODFrameEncoder.uncompressedUpload(frame: frame, chunkSize: 0)
        }
    }
}
