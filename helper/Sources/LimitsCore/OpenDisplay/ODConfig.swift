import Foundation

// Config read (0x0040), the stored-config container and the 0x20 display
// packet, from Firmware_Unified shared/protocol/opendisplay_protocol.h
// (CMD_CONFIG_READ, rules 11.1 (5)-(6) and 11.2 (6)-(8)),
// shared/protocol/opendisplay_structs.h (struct DisplayConfig) and
// shared/core/od_config_read.c, at 72568c570813e67022e0bcc7d2791eac149cd5a4.

/// CRC-16/CCITT-FALSE: polynomial 0x1021, initial value 0xFFFF, no
/// reflection, no final XOR. Its check value for "123456789" is 0x29B1.
public enum ODCRC16 {
    public static func ccittFalse<Bytes: Sequence>(_ bytes: Bytes) -> UInt16 where Bytes.Element == UInt8 {
        var crc: UInt16 = 0xFFFF
        for byte in bytes {
            crc ^= UInt16(byte) << 8
            for _ in 0..<8 {
                crc = crc & 0x8000 != 0 ? (crc << 1) ^ 0x1021 : crc << 1
            }
        }
        return crc
    }
}

/// Reassembles the notifications that answer `00 40`.
///
/// Chunk 0 is `00 40 | 00 00 | total:2 LE | data`, and chunk n is
/// `00 40 | n:2 LE | data`, each frame at most 100 bytes (rule 11.1 (5)).
/// Chunks arrive in order. An exact repeat of the chunk just received, which
/// a Bluetooth stack can deliver, is dropped (rule 11.2 (6)).
public struct ODConfigReader: Sendable {
    public enum ReadError: Error, Equatable {
        /// `FF 40 00 00`, or a total of 0: the display has no stored config.
        case noConfig
        /// The display refused the read some other way.
        case refused(ODRefusal)
        /// A notification that is not a config-read chunk.
        case notAConfigChunk(Data)
        /// A chunk out of order, or a different chunk under a number already seen.
        case unexpectedChunk(expected: Int, got: Int)
        /// A notification after the config was complete.
        case alreadyComplete
        /// The notifications ended before `total` bytes arrived.
        case incomplete(received: Int, total: Int?)
    }

    private var data = Data()
    private var total: Int?
    private var nextChunk = 0
    private var previousFrame: Data?

    public init() {}

    /// The reassembled config once every byte has arrived, else `nil`.
    public var config: Data? {
        guard let total, data.count >= total else { return nil }
        return data.prefix(total)
    }

    public var isComplete: Bool { config != nil }

    /// Takes one notification. Returns `true` once the config is complete.
    @discardableResult
    public mutating func add(_ frame: Data) throws -> Bool {
        let bytes = [UInt8](frame)
        if frame == previousFrame { return isComplete }
        if isComplete { throw ReadError.alreadyComplete }

        if bytes.count >= 2, bytes[1] == ODOpcode.configRead.echo, bytes[0] != 0x00 {
            let reply = try? ODReply(decoding: frame)
            if let refusal = reply?.refusal {
                throw refusal == .noConfig ? ReadError.noConfig : ReadError.refused(refusal)
            }
        }
        guard bytes.count >= 4, bytes[0] == 0x00, bytes[1] == ODOpcode.configRead.echo else {
            throw ReadError.notAConfigChunk(frame)
        }
        let number = Int(bytes[2]) | Int(bytes[3]) << 8
        guard number == nextChunk else {
            throw ReadError.unexpectedChunk(expected: nextChunk, got: number)
        }
        var start = 4
        if number == 0 {
            guard bytes.count >= 6 else { throw ReadError.notAConfigChunk(frame) }
            let declared = Int(bytes[4]) | Int(bytes[5]) << 8
            guard declared > 0 else { throw ReadError.noConfig }
            total = declared
            start = 6
        }
        data.append(contentsOf: bytes[start...])
        nextChunk += 1
        previousFrame = frame
        return isComplete
    }

    /// Reassembles a whole list of notifications.
    public static func reassemble(_ notifications: [Data]) throws -> Data {
        var reader = ODConfigReader()
        for frame in notifications { try reader.add(frame) }
        guard let config = reader.config else {
            throw ReadError.incomplete(received: reader.data.count, total: reader.total)
        }
        return config
    }
}

/// One packet of a stored config.
public struct ODConfigPacket: Hashable, Sendable {
    /// Offset of the packet header in the config.
    public let offset: Int
    /// The header's instance number. Readers ignore it.
    public let number: UInt8
    public let type: UInt8
    public let headerLength: Int
    public let payload: Data
}

/// A stored OpenDisplay config: `[length:2 LE][version:1][packets...][crc:2 LE]`.
public struct ODConfig: Hashable, Sendable {
    public enum ParseError: Error, Equatable {
        case tooShort(Int)
        /// A legacy packet type (below 0x80) whose size is not known.
        case unknownPacketType(UInt8, offset: Int)
        /// The packets do not end exactly where the CRC starts.
        case packetsOverrun(end: Int, crcOffset: Int)
        /// One of 0x01, 0x02, 0x04, 0x20 is missing (rule 11.2 (6)).
        case missingPacket(UInt8)
        /// No 0x20 packet with `instance_number` 0.
        case noModeZeroDisplay
    }

    /// The whole config as read, CRC included.
    public let raw: Data
    /// Byte 2.
    public let version: UInt8
    public let packets: [ODConfigPacket]
    /// The 0x20 packet whose payload says `instance_number` 0: the one mode 0 uses.
    public let display: ODDisplayConfig
    /// The CRC in the last two bytes, little-endian.
    public let storedCRC: UInt16
    /// The CRC computed over the config without its CRC, with the length field
    /// (bytes 0-1) taken as zero.
    public let computedCRC: UInt16

    /// A mismatch should be logged, not treated as fatal (rule 11.2 (6)).
    public var crcMatches: Bool { storedCRC == computedCRC }

    /// Payload sizes of legacy packets (types 0x00-0x7F), from py-opendisplay
    /// 8.13.1's table, which follows opendisplay_structs.h.
    public static let legacyPayloadSizes: [UInt8: Int] = [
        0x01: 22, 0x02: 22, 0x04: 30, 0x20: 46, 0x21: 22,
        0x23: 30, 0x24: 30, 0x25: 30, 0x26: 160, 0x27: 64,
        0x28: 32, 0x29: 32, 0x2A: 32, 0x2B: 32, 0x2C: 288, 0x2D: 128,
    ]

    public init(parsing raw: Data) throws {
        let bytes = [UInt8](raw)
        guard bytes.count >= 5 else { throw ParseError.tooShort(bytes.count) }
        self.raw = raw
        version = bytes[2]
        let crcOffset = bytes.count - 2
        storedCRC = UInt16(bytes[crcOffset]) | UInt16(bytes[crcOffset + 1]) << 8
        computedCRC = ODCRC16.ccittFalse([0, 0] + bytes[2..<crcOffset])

        var packets: [ODConfigPacket] = []
        var offset = 3
        while offset + 2 <= crcOffset {
            let number = bytes[offset], type = bytes[offset + 1]
            let header: Int, size: Int
            if type >= 0x80 {
                guard offset + 4 <= crcOffset else {
                    throw ParseError.packetsOverrun(end: offset + 4, crcOffset: crcOffset)
                }
                header = 4
                size = Int(bytes[offset + 2]) | Int(bytes[offset + 3]) << 8
            } else {
                guard let known = Self.legacyPayloadSizes[type] else {
                    throw ParseError.unknownPacketType(type, offset: offset)
                }
                header = 2
                size = known
            }
            let end = offset + header + size
            guard end <= crcOffset else { throw ParseError.packetsOverrun(end: end, crcOffset: crcOffset) }
            packets.append(ODConfigPacket(
                offset: offset, number: number, type: type, headerLength: header,
                payload: Data(bytes[(offset + header)..<end])))
            offset = end
        }
        guard offset == crcOffset else { throw ParseError.packetsOverrun(end: offset, crcOffset: crcOffset) }

        for required: UInt8 in [0x01, 0x02, 0x04, 0x20] where !packets.contains(where: { $0.type == required }) {
            throw ParseError.missingPacket(required)
        }
        guard let displayPacket = packets.first(where: { $0.type == 0x20 && $0.payload.first == 0 }) else {
            throw ParseError.noModeZeroDisplay
        }
        self.packets = packets
        display = ODDisplayConfig(payload: displayPacket.payload)
    }

    /// Reassembles config-read notifications and parses the result.
    public init(notifications: [Data]) throws {
        try self.init(parsing: ODConfigReader.reassemble(notifications))
    }
}

/// The 46-byte payload of a 0x20 display packet (`struct DisplayConfig` in
/// opendisplay_structs.h). Integers are little-endian.
public struct ODDisplayConfig: Hashable, Sendable {
    public static let payloadSize = 46

    public var instanceNumber: UInt8
    public var displayTechnology: UInt8
    public var panelICType: UInt16
    /// Native controller orientation.
    public var pixelWidth: UInt16
    /// Native controller orientation.
    public var pixelHeight: UInt16
    public var activeWidthMM: UInt16
    public var activeHeightMM: UInt16
    /// `legacy_tag_type` in the firmware.
    public var tagType: UInt16
    /// Quarter turns clockwise, 0-3.
    public var rotationIndex: UInt8
    public var resetPin: UInt8
    public var busyPin: UInt8
    public var dcPin: UInt8
    public var csPin: UInt8
    public var dataPin: UInt8
    public var partialUpdateSupport: UInt8
    /// 0 is MONO.
    public var colorScheme: UInt8
    public var transmissionModes: UInt8
    public var clkPin: UInt8
    /// `cs_pin_2`, `aux_pin_1` … `aux_pin_6`.
    public var reservedPins: Data
    public var fullUpdateMC: UInt16
    /// Frame layout, bytes 33-41 (rule 11.5): all zero is a linear frame.
    public var frameSplit: UInt8
    public var frameScan: UInt8
    public var partWidth: UInt16
    public var partStride: UInt16
    public var planeInvert: UInt8
    public var pixelPack: UInt8
    public var rowOrder: UInt8
    /// Bytes 42-45, which must be zero.
    public var reserved: Data

    /// Parses a payload of at least 46 bytes; bytes beyond 46 are ignored.
    public init(payload: Data) {
        var bytes = [UInt8](payload)
        if bytes.count < Self.payloadSize {
            bytes += [UInt8](repeating: 0, count: Self.payloadSize - bytes.count)
        }
        func u16(_ at: Int) -> UInt16 { UInt16(bytes[at]) | UInt16(bytes[at + 1]) << 8 }
        instanceNumber = bytes[0]
        displayTechnology = bytes[1]
        panelICType = u16(2)
        pixelWidth = u16(4)
        pixelHeight = u16(6)
        activeWidthMM = u16(8)
        activeHeightMM = u16(10)
        tagType = u16(12)
        rotationIndex = bytes[14]
        resetPin = bytes[15]
        busyPin = bytes[16]
        dcPin = bytes[17]
        csPin = bytes[18]
        dataPin = bytes[19]
        partialUpdateSupport = bytes[20]
        colorScheme = bytes[21]
        transmissionModes = bytes[22]
        clkPin = bytes[23]
        reservedPins = Data(bytes[24..<31])
        fullUpdateMC = u16(31)
        frameSplit = bytes[33]
        frameScan = bytes[34]
        partWidth = u16(35)
        partStride = u16(37)
        planeInvert = bytes[39]
        pixelPack = bytes[40]
        rowOrder = bytes[41]
        reserved = Data(bytes[42..<46])
    }

    /// `color_scheme` 0.
    public static let monoColorScheme: UInt8 = 0

    /// The panel rotation as a `PanelRotation` (taken modulo 4).
    public var rotation: PanelRotation { PanelRotation(quarterTurns: Int(rotationIndex)) }

    /// True when `transmission_modes` bit 0 (or its deprecated alias, bit 1)
    /// says the display inflates zlib.
    public var supportsZlib: Bool { transmissionModes & 0x03 != 0 }

    /// True when `transmission_modes` bit 4 offers PIPE_WRITE (0x0080), which
    /// Limits v1 does not use.
    public var supportsPipeWrite: Bool { transmissionModes & 0x10 != 0 }

    /// True when bytes 33-41 are all zero.
    public var hasLinearFrameLayout: Bool {
        frameSplit == 0 && frameScan == 0 && partWidth == 0 && partStride == 0
            && planeInvert == 0 && pixelPack == 0 && rowOrder == 0
    }

    public var reservedIsZero: Bool { reserved.allSatisfy { $0 == 0 } }

    /// The size to draw at: the native size for rotation 0 and 180, and the
    /// transposed size for 90 and 270.
    public var logicalSize: (width: Int, height: Int) {
        rotation.logicalSize(nativeWidth: Int(pixelWidth), nativeHeight: Int(pixelHeight))
    }

    /// Bytes in a linear MONO frame: `ceil(pixel_width / 8) × pixel_height`.
    public var monoFrameByteCount: Int { (Int(pixelWidth) + 7) / 8 * Int(pixelHeight) }
}
