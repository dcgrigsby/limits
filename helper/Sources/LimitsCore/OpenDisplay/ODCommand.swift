import Foundation

// OpenDisplay command framing, from Firmware_Unified
// shared/protocol/opendisplay_protocol.h ("UNIVERSAL FRAMING", SECTION 2 and
// SECTION 11) at 72568c570813e67022e0bcc7d2791eac149cd5a4. docs/opendisplay-protocol.md
// records the points this code relies on and where each comes from.

/// A 2-byte OpenDisplay opcode. On the wire it is big-endian (`0x0040` is
/// `00 40`); replies echo only its low byte.
public struct ODOpcode: RawRepresentable, Hashable, Sendable, CustomStringConvertible {
    public let rawValue: UInt16

    public init(rawValue: UInt16) { self.rawValue = rawValue }

    public static let configRead = ODOpcode(rawValue: 0x0040)
    public static let firmwareVersion = ODOpcode(rawValue: 0x0043)
    public static let readIdent = ODOpcode(rawValue: 0x0046)
    public static let directWriteStart = ODOpcode(rawValue: 0x0070)
    public static let directWriteData = ODOpcode(rawValue: 0x0071)
    public static let directWriteEnd = ODOpcode(rawValue: 0x0072)

    /// The byte a reply echoes in position 1.
    public var echo: UInt8 { UInt8(truncatingIfNeeded: rawValue) }

    public var description: String { String(format: "0x%04X", rawValue) }
}

/// Echo bytes that only appear in replies: the refresh result the display
/// sends on its own after `0x0072`.
public enum ODEcho {
    /// `00 73`: the refresh finished (BUSY released).
    public static let refreshSucceeded: UInt8 = 0x73
    /// `00 74`: BUSY never released within the display's timeout.
    public static let refreshTimedOut: UInt8 = 0x74
}

/// The refresh byte of `0x0072`.
public enum ODRefreshMode: UInt8, Sendable, Hashable {
    case full = 0
    case fast = 1
}

/// A host-to-display command that Limits sends.
public enum ODCommand: Hashable, Sendable {
    /// `00 40`: read the stored config (replies are chunked; see `ODConfigReader`).
    case configRead
    /// `00 43`: firmware version.
    case firmwareVersion
    /// `00 46`: identify the display.
    case readIdent
    /// `00 70`: start an upload. With `compressed`, the payload is
    /// `[uncompressed_size:4 LE][first zlib bytes]`; without it, START has no payload.
    case directWriteStart(compressed: CompressedStart?)
    /// `00 71`: up to 230 bytes of the frame or of the zlib stream.
    case directWriteData(Data)
    /// `00 72 <refresh>`: end the upload and refresh.
    case directWriteEnd(ODRefreshMode)

    public struct CompressedStart: Hashable, Sendable {
        /// The frame size before compression.
        public var uncompressedSize: UInt32
        /// The first bytes of the zlib stream, carried in START itself.
        public var inline: Data

        public init(uncompressedSize: UInt32, inline: Data) {
            self.uncompressedSize = uncompressedSize
            self.inline = inline
        }
    }

    public var opcode: ODOpcode {
        switch self {
        case .configRead: .configRead
        case .firmwareVersion: .firmwareVersion
        case .readIdent: .readIdent
        case .directWriteStart: .directWriteStart
        case .directWriteData: .directWriteData
        case .directWriteEnd: .directWriteEnd
        }
    }

    /// The characteristic value to write: the big-endian opcode, then the payload.
    public var encoded: Data {
        var bytes = Data([UInt8(opcode.rawValue >> 8), UInt8(opcode.rawValue & 0xFF)])
        switch self {
        case .configRead, .firmwareVersion, .readIdent:
            break
        case .directWriteStart(let compressed):
            if let compressed {
                bytes.append(contentsOf: compressed.uncompressedSize.littleEndianBytes)
                bytes.append(compressed.inline)
            }
        case .directWriteData(let chunk):
            bytes.append(chunk)
        case .directWriteEnd(let refresh):
            bytes.append(refresh.rawValue)
        }
        return bytes
    }

    public enum DecodeError: Error, Equatable {
        case tooShort
        case unknownOpcode(UInt16)
        /// A START with 1 to 3 payload bytes, which the display refuses (rule 11.1 (7)).
        case badStartPayload(Int)
        case badEndPayload(Data)
    }

    /// Reads a command back from its bytes (for transcripts and fakes).
    public init(decoding bytes: Data) throws {
        let raw = [UInt8](bytes)
        guard raw.count >= 2 else { throw DecodeError.tooShort }
        let opcode = UInt16(raw[0]) << 8 | UInt16(raw[1])
        let payload = Data(raw[2...])
        switch ODOpcode(rawValue: opcode) {
        case .configRead: self = .configRead
        case .firmwareVersion: self = .firmwareVersion
        case .readIdent: self = .readIdent
        case .directWriteStart:
            if payload.isEmpty {
                self = .directWriteStart(compressed: nil)
            } else if payload.count >= 4 {
                let p = [UInt8](payload)
                let size = UInt32(p[0]) | UInt32(p[1]) << 8 | UInt32(p[2]) << 16 | UInt32(p[3]) << 24
                self = .directWriteStart(compressed: CompressedStart(uncompressedSize: size, inline: Data(p[4...])))
            } else {
                throw DecodeError.badStartPayload(payload.count)
            }
        case .directWriteData: self = .directWriteData(payload)
        case .directWriteEnd:
            // A bare 00 72 means a full refresh (2.9); an etag tail belongs to an extension.
            guard let first = payload.first else { self = .directWriteEnd(.full); return }
            guard payload.count == 1, let mode = ODRefreshMode(rawValue: first) else {
                throw DecodeError.badEndPayload(payload)
            }
            self = .directWriteEnd(mode)
        default:
            throw DecodeError.unknownOpcode(opcode)
        }
    }
}

// MARK: - Replies

/// Why a display refused a command, decoded from a reply frame by the rules
/// in opendisplay_protocol.h 11.2 (5) and (12). A NACK's error byte only has
/// meaning for the opcode it echoes, so decoding looks at both.
public enum ODRefusal: Hashable, Sendable {
    /// `FF <cmd>`: refused, or the display does not know the command.
    case refused
    /// `FF 40 00 00`, or a config read whose total is 0: there is no stored
    /// config, so the display cannot take an upload.
    case noConfig
    /// `FF 70 08 00`: the display needs a config update (drive data) first.
    case needsConfigUpdate
    /// `FF 70 09 00`: the panel stayed busy. Retry once after at least 5 s.
    case panelBusy
    /// `FF 41|42 02 00`: the configuration is read-only.
    case configReadOnly
    /// `FF <cmd> FE` (3 bytes): the frame was longer than the display takes,
    /// which is a client bug.
    case frameTooLong
    /// `FF <cmd> FD`: the display is in claim mode (setup in progress after a
    /// first flash, up to 10 minutes). Try later.
    case claimMode
    /// `00 <cmd> FE` (firmware 3.x) or `FE <cmd>` (older firmware): the
    /// display is claimed and needs the owner's key, which Limits does not have.
    case claimed
    /// Any other `FF` reply: fail, and restart from START next time.
    case other(code: UInt8?, data: Data)

    /// A sentence for the menu bar and the logs.
    public var message: String {
        switch self {
        case .refused: "The display refused the command or does not support it."
        case .noConfig: "The display has no configuration, so it cannot show an image. Configure it with the OpenDisplay toolbox."
        case .needsConfigUpdate: "The display needs a configuration update before it can show an image."
        case .panelBusy: "The display's panel is busy."
        case .configReadOnly: "The display's configuration is read-only."
        case .frameTooLong: "The display rejected a frame as too long (a bug in Limits)."
        case .claimMode: "The display is being set up (claim mode). Try again in a few minutes."
        case .claimed: "The display is claimed and needs its owner's key. Limits does not support encrypted displays."
        case .other(let code?, _): String(format: "The display reported error 0x%02X.", code)
        case .other(nil, _): "The display reported an error."
        }
    }

    /// True when Limits should stop and tell the user rather than retry: the
    /// security refusals of rule 11.2 (5).
    public var isSecurityRefusal: Bool { self == .claimMode || self == .claimed }
}

/// A notification from the display: `[status][cmd_echo][data...]`.
public struct ODReply: Hashable, Sendable {
    public enum Status: Hashable, Sendable {
        case ack
        case refused(ODRefusal)
    }

    /// The low byte of the command this answers (or `0x73` / `0x74` for a refresh result).
    public let echo: UInt8
    public let status: Status
    /// The bytes after the echo, for an ACK (a config chunk, IDENT and so on).
    public let data: Data
    /// The whole frame as received.
    public let raw: Data

    public enum DecodeError: Error, Equatable {
        case tooShort(Data)
        case unknownStatus(UInt8)
    }

    public init(decoding frame: Data) throws {
        let bytes = [UInt8](frame)
        guard bytes.count >= 2 else { throw DecodeError.tooShort(frame) }
        raw = frame
        echo = bytes[1]
        let tail = Data(bytes[2...])
        switch bytes[0] {
        case 0x00:
            // 3.x security gate: exactly [00][cmd][FE].
            if bytes.count == 3, bytes[2] == 0xFE {
                status = .refused(.claimed)
                data = Data()
            } else {
                status = .ack
                data = tail
            }
        case 0xFE:
            status = .refused(.claimed)
            data = Data()
        case 0xFF:
            status = .refused(Self.refusal(echo: bytes[1], tail: [UInt8](tail)))
            data = Data()
        default:
            throw DecodeError.unknownStatus(bytes[0])
        }
    }

    private static func refusal(echo: UInt8, tail: [UInt8]) -> ODRefusal {
        if tail.isEmpty { return .refused }
        if tail == [0xFE] { return .frameTooLong }
        if tail.first == 0xFD { return .claimMode }
        switch (echo, tail) {
        case (0x40, [0x00, 0x00]): return .noConfig
        case (0x70, [0x08, 0x00]): return .needsConfigUpdate
        case (0x70, [0x09, 0x00]): return .panelBusy
        case (0x41, [0x02, 0x00]), (0x42, [0x02, 0x00]): return .configReadOnly
        default: return .other(code: tail.first, data: Data(tail))
        }
    }

    public var isAck: Bool { status == .ack }

    /// True for an ACK that answers `opcode`.
    public func acknowledges(_ opcode: ODOpcode) -> Bool { isAck && echo == opcode.echo }

    public var refusal: ODRefusal? {
        if case .refused(let refusal) = status { return refusal }
        return nil
    }
}

extension UInt32 {
    var littleEndianBytes: [UInt8] {
        [UInt8(self & 0xFF), UInt8(self >> 8 & 0xFF), UInt8(self >> 16 & 0xFF), UInt8(self >> 24 & 0xFF)]
    }
}
