import Foundation
@testable import LimitsCore

/// A scripted OpenDisplay device for `ODUploader` tests.
///
/// By default it behaves like a healthy display: it answers `0x0040` with
/// `configNotifications`, `0x0046` with `identReply`, START and DATA with
/// their ACKs, and END with `00 72` then `00 73`. `responder` overrides that
/// per command; it gets the command and how many times that opcode was
/// written before (across connections), and returns `nil` for the default.
actor FakeTransport: ODTransport {
    enum Step: Sendable {
        /// Send these notifications, in order.
        case reply([Data])
        /// Say nothing (for timeouts).
        case silence
        /// Drop the link after the write: the notification stream finishes.
        case dropLink
        /// Drop the link before the write, so the write itself fails.
        case failWrite
    }

    typealias Responder = @Sendable (_ command: ODCommand, _ occurrence: Int) -> Step?

    let configNotifications: [Data]
    var identReply = Data([0x00, 0x46, 0x01, 0x02])
    var dataChunkLimit = ODFrameEncoder.maxDataChunk
    private let responder: Responder

    /// Connections that fail before one succeeds.
    var failingConnects = 0

    private(set) var connectCount = 0
    private(set) var disconnectCount = 0
    /// Every write, across connections.
    private(set) var writes: [Data] = []
    /// `> hex` for writes and `< hex` for notifications, in order, plus
    /// `connect` and `disconnect` lines.
    private(set) var log: [String] = []
    /// Writes made while the previous write had no reply yet.
    private(set) var writesInFlightTogether = 0

    private var connected = false
    private var continuation: AsyncStream<Data>.Continuation?
    private var awaitingReply = false
    private var occurrences: [UInt16: Int] = [:]

    init(configNotifications: [Data], responder: @escaping Responder = { _, _ in nil }) {
        self.configNotifications = configNotifications
        self.responder = responder
    }

    func setFailingConnects(_ count: Int) { failingConnects = count }
    func setIdentReply(_ reply: Data) { identReply = reply }

    /// The writes after the last `connect`.
    var writesOfLastConnection: [Data] {
        guard let index = log.lastIndex(of: "connect") else { return [] }
        return log[index...].filter { $0.hasPrefix("> ") }.map { Self.data(hex: String($0.dropFirst(2))) }
    }

    // MARK: ODTransport

    func connect() async throws {
        if failingConnects > 0 {
            failingConnects -= 1
            throw ODTransportError.connectFailed("not in range")
        }
        connected = true
        connectCount += 1
        awaitingReply = false
        log.append("connect")
    }

    func enableNotifications() async throws -> AsyncStream<Data> {
        guard connected else { throw ODTransportError.disconnected }
        let (stream, continuation) = AsyncStream<Data>.makeStream()
        self.continuation = continuation
        return stream
    }

    func write(_ value: Data) async throws {
        guard connected else { throw ODTransportError.disconnected }
        let command = try ODCommand(decoding: value)
        let occurrence = occurrences[command.opcode.rawValue, default: 0]
        occurrences[command.opcode.rawValue] = occurrence + 1
        let step = responder(command, occurrence) ?? defaultStep(for: command)
        if case .failWrite = step {
            dropLink()
            throw ODTransportError.disconnected
        }
        if awaitingReply { writesInFlightTogether += 1 }
        writes.append(value)
        log.append("> " + Self.hex(value))
        awaitingReply = true
        switch step {
        case .reply(let frames):
            for frame in frames { notify(frame) }
        case .silence, .failWrite:
            break
        case .dropLink:
            dropLink()
        }
    }

    func disconnect() async {
        disconnectCount += 1
        if connected || continuation != nil { log.append("disconnect") }
        connected = false
        continuation?.finish()
        continuation = nil
    }

    func maximumDataChunk() async -> Int { dataChunkLimit }

    // MARK: Helpers

    private func notify(_ frame: Data) {
        awaitingReply = false
        log.append("< " + Self.hex(frame))
        continuation?.yield(frame)
    }

    private func dropLink() {
        connected = false
        log.append("drop")
        continuation?.finish()
        continuation = nil
    }

    private func defaultStep(for command: ODCommand) -> Step {
        switch command {
        case .configRead: .reply(configNotifications)
        case .readIdent: .reply([identReply])
        case .firmwareVersion: .reply([Data([0x00, 0x43, 0x03, 0x00])])
        case .directWriteStart: .reply([Data([0x00, 0x70])])
        case .directWriteData: .reply([Data([0x00, 0x71])])
        case .directWriteEnd: .reply([Data([0x00, 0x72]), Data([0x00, 0x73])])
        }
    }

    static func hex(_ data: Data) -> String { data.map { String(format: "%02x", $0) }.joined() }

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
}
