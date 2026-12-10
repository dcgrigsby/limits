import Foundation

/// A link to one OpenDisplay device, as `ODUploader` drives it. LimitsBLE
/// implements it with CoreBluetooth; the tests use a scripted fake.
///
/// The contract:
/// - `connect()` opens the link. It may be called again after `disconnect()`
///   or after the link dropped, and each call starts a fresh connection.
/// - `enableNotifications()` subscribes to the display's notifications and
///   returns them in arrival order. **The stream finishes when the link drops**;
///   the uploader treats that as a disconnect.
/// - `write(_:)` writes one characteristic value (a 2-byte big-endian opcode
///   plus payload, see `ODCommand.encoded`). It throws
///   `ODTransportError.disconnected` once the link is gone. It must not block
///   waiting for a reply: replies arrive as notifications.
/// - `disconnect()` closes the link and finishes the notification stream. It
///   is safe to call when already disconnected.
public protocol ODTransport: Sendable {
    func connect() async throws
    func enableNotifications() async throws -> AsyncStream<Data>
    func write(_ value: Data) async throws
    func disconnect() async

    /// The largest DATA payload this link carries in one write: at most
    /// `ODFrameEncoder.maxDataChunk` (230). A BLE link with a smaller MTU
    /// returns `maximumWriteValueLength - 2` (the opcode takes 2 bytes).
    func maximumDataChunk() async -> Int
}

extension ODTransport {
    public func maximumDataChunk() async -> Int { ODFrameEncoder.maxDataChunk }
}

/// Failures a transport reports.
public enum ODTransportError: Error, Hashable, Sendable {
    /// The link is down, or dropped during the call.
    case disconnected
    /// The device was not found or would not connect.
    case connectFailed(String)
    /// Anything else the stack reported.
    case failed(String)
}

extension ODTransportError: CustomStringConvertible {
    /// The transport's own words, so `ODUploadError` messages read as sentences.
    public var description: String {
        switch self {
        case .disconnected: "the link dropped"
        case .connectFailed(let detail), .failed(let detail): detail
        }
    }
}
