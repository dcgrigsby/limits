import CoreBluetooth
import Foundation
import LimitsCore

/// The CoreBluetooth `ODTransport`: one OpenDisplay peripheral, its 0x2446
/// service and characteristic, notifications and writes. `ODUploader` drives it.
///
/// All CoreBluetooth state lives on the central's queue; the async methods
/// hop onto it and wait for the delegate callbacks.
public final class ODBLETransport: NSObject, ODTransport, @unchecked Sendable {
    /// Time limits for each Bluetooth step. CoreBluetooth never times out a
    /// connection attempt by itself.
    public struct Timing: Sendable, Hashable {
        /// Finding the peripheral by scanning when CoreBluetooth does not know it.
        public var locate: Duration = .seconds(15)
        public var connect: Duration = .seconds(15)
        public var discovery: Duration = .seconds(10)
        public var notify: Duration = .seconds(10)
        /// An ATT write confirmation, or room to write without response.
        public var write: Duration = .seconds(10)
        public var disconnect: Duration = .seconds(5)

        public init() {}
        public static let standard = Timing()
    }

    public let identifier: UUID
    public let timing: Timing
    private let central: ODBLECentral
    private let pending: BLEPendingOperations
    private var queue: DispatchQueue { central.queue }

    // On the central's queue.
    private var peripheral: CBPeripheral?
    private var characteristic: CBCharacteristic?
    private var connected = false
    private var notifications: AsyncStream<Data>.Continuation?

    init(identifier: UUID, central: ODBLECentral, timing: Timing) {
        self.identifier = identifier
        self.central = central
        self.timing = timing
        pending = BLEPendingOperations(queue: central.queue)
    }

    // MARK: ODTransport

    public func connect() async throws {
        do {
            try await central.locate(identifier, timeout: timing.locate)
            try await pending.wait("connect", timeout: timing.connect, timeoutError: ODBLEError.timedOut("connect")) { [self] in
                guard let peripheral = central.peripheral(identifier) else {
                    pending.resume("connect", with: .failure(ODBLEError.deviceNotFound(identifier)))
                    return
                }
                finishNotifications()
                characteristic = nil
                self.peripheral = peripheral
                peripheral.delegate = self
                central.connect(peripheral, for: self)
            }
            try await pending.wait("services", timeout: timing.discovery, timeoutError: ODBLEError.timedOut("service discovery")) { [self] in
                guard connected, let peripheral else { return pending.resume("services", with: .failure(ODBLEError.disconnected)) }
                peripheral.discoverServices([ODBLEIdentifiers.service])
            }
            try await pending.wait(
                "characteristics", timeout: timing.discovery, timeoutError: ODBLEError.timedOut("characteristic discovery")
            ) { [self] in
                guard connected, let peripheral else {
                    return pending.resume("characteristics", with: .failure(ODBLEError.disconnected))
                }
                guard let service = peripheral.services?.first(where: { $0.uuid == ODBLEIdentifiers.service }) else {
                    return pending.resume("characteristics", with: .failure(ODBLEError.serviceNotFound))
                }
                peripheral.discoverCharacteristics([ODBLEIdentifiers.characteristic], for: service)
            }
        } catch let error as ODBLEError {
            // ODUploadError wraps this in its own sentence.
            throw ODTransportError.connectFailed(String(error.description.trimmingSuffix(".")))
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw ODTransportError.connectFailed(String(describing: error))
        }
    }

    /// Subscribes to the characteristic. The stream is in place before the
    /// subscription, so no notification is missed, and it finishes when the
    /// link drops or `disconnect()` runs.
    public func enableNotifications() async throws -> AsyncStream<Data> {
        let (stream, continuation) = AsyncStream.makeStream(of: Data.self, bufferingPolicy: .unbounded)
        do {
            try await pending.wait("notify", timeout: timing.notify, timeoutError: ODBLEError.timedOut("enable notifications")) { [self] in
                guard connected, let peripheral, let characteristic else {
                    continuation.finish()
                    return pending.resume("notify", with: .failure(ODBLEError.disconnected))
                }
                finishNotifications()
                notifications = continuation
                if characteristic.isNotifying {
                    pending.resume("notify")
                } else {
                    peripheral.setNotifyValue(true, for: characteristic)
                }
            }
        } catch ODBLEError.disconnected {
            throw ODTransportError.disconnected
        } catch let error as ODBLEError {
            throw ODTransportError.failed(String(error.description.trimmingSuffix(".")))
        }
        return stream
    }

    public func write(_ value: Data) async throws {
        let type: CBCharacteristicWriteType = try queue.sync {
            guard connected, let peripheral, let characteristic else { throw ODTransportError.disconnected }
            let type = ODBLEWrites.writeType(for: value, properties: characteristic.properties)
            let limit = peripheral.maximumWriteValueLength(for: type)
            guard value.count <= limit else {
                throw ODTransportError.failed("a \(value.count)-byte write exceeds the link's \(limit)-byte limit")
            }
            return type
        }
        do {
            if type == .withResponse {
                try await pending.wait("write", timeout: timing.write, timeoutError: ODBLEError.timedOut("write")) { [self] in
                    guard connected, let peripheral, let characteristic else {
                        return pending.resume("write", with: .failure(ODBLEError.disconnected))
                    }
                    peripheral.writeValue(value, for: characteristic, type: .withResponse)
                }
            } else {
                // Without response, CoreBluetooth drops a write it has no room
                // for, so wait until it says it can send.
                try await pending.wait("ready", timeout: timing.write, timeoutError: ODBLEError.timedOut("write")) { [self] in
                    guard connected, let peripheral, let characteristic else {
                        return pending.resume("ready", with: .failure(ODBLEError.disconnected))
                    }
                    if peripheral.canSendWriteWithoutResponse {
                        peripheral.writeValue(value, for: characteristic, type: .withoutResponse)
                        pending.resume("ready")
                    } else {
                        pendingWrite = value
                    }
                }
            }
        } catch ODBLEError.disconnected {
            throw ODTransportError.disconnected
        } catch let error as ODBLEError {
            throw ODTransportError.failed(String(error.description.trimmingSuffix(".")))
        }
    }

    public func disconnect() async {
        let wasLinked: Bool = queue.sync {
            guard let peripheral, peripheral.state != .disconnected else {
                cleanUp()
                return false
            }
            return true
        }
        if wasLinked {
            try? await pending.wait("disconnect", timeout: timing.disconnect, timeoutError: ODBLEError.timedOut("disconnect")) { [self] in
                guard let peripheral, peripheral.state != .disconnected else { return pending.resume("disconnect") }
                central.cancelConnection(peripheral)
            }
        }
        queue.sync { cleanUp() }
    }

    public func maximumDataChunk() async -> Int {
        queue.sync {
            guard connected, let peripheral else { return ODFrameEncoder.maxDataChunk }
            let type = characteristic.map {
                ODBLEWrites.writeType(for: Data([0x00, 0x71]), properties: $0.properties)
            } ?? .withoutResponse
            return ODBLEWrites.dataChunkSize(maximumWriteValueLength: peripheral.maximumWriteValueLength(for: type))
        }
    }

    // MARK: Events from ODBLECentral (on the queue)

    func didConnect() {
        connected = true
        pending.resume("connect")
    }

    func didFailToConnect(_ error: (any Error)?) {
        connected = false
        pending.resume("connect", with: .failure(ODBLEError.connectFailed(error?.localizedDescription ?? "unknown error")))
    }

    /// The link dropped: by request, by the device, or because Bluetooth went off.
    func linkLost(_ error: ODBLEError) {
        let wasConnected = connected
        connected = false
        characteristic = nil
        pendingWrite = nil
        finishNotifications()
        pending.resume("disconnect")
        pending.failAll(wasConnected ? ODBLEError.disconnected : error)
        central.release(self)
    }

    // MARK: Private (on the queue)

    private var pendingWrite: Data?

    private func finishNotifications() {
        notifications?.finish()
        notifications = nil
    }

    private func cleanUp() {
        connected = false
        characteristic = nil
        pendingWrite = nil
        finishNotifications()
        peripheral?.delegate = nil
        peripheral = nil
        central.release(self)
    }
}

extension ODBLETransport: CBPeripheralDelegate {
    public func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: (any Error)?) {
        if let error { return pending.resume("services", with: .failure(ODBLEError.connectFailed(error.localizedDescription))) }
        guard peripheral.services?.contains(where: { $0.uuid == ODBLEIdentifiers.service }) == true else {
            return pending.resume("services", with: .failure(ODBLEError.serviceNotFound))
        }
        pending.resume("services")
    }

    public func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: (any Error)?) {
        if let error {
            return pending.resume("characteristics", with: .failure(ODBLEError.connectFailed(error.localizedDescription)))
        }
        guard let found = service.characteristics?.first(where: { $0.uuid == ODBLEIdentifiers.characteristic }) else {
            return pending.resume("characteristics", with: .failure(ODBLEError.characteristicNotFound))
        }
        characteristic = found
        pending.resume("characteristics")
    }

    public func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: (any Error)?) {
        guard characteristic.uuid == ODBLEIdentifiers.characteristic else { return }
        if let error { return pending.resume("notify", with: .failure(ODBLEError.notificationsFailed(error.localizedDescription))) }
        if characteristic.isNotifying { pending.resume("notify") }
    }

    public func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: (any Error)?) {
        guard error == nil, characteristic.uuid == ODBLEIdentifiers.characteristic, let value = characteristic.value else { return }
        notifications?.yield(value)
    }

    public func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: (any Error)?) {
        if let error { return pending.resume("write", with: .failure(ODBLEError.writeFailed(error.localizedDescription))) }
        pending.resume("write")
    }

    public func peripheralIsReady(toSendWriteWithoutResponse peripheral: CBPeripheral) {
        guard let value = pendingWrite else { return }
        guard connected, let characteristic else { return }
        guard peripheral.canSendWriteWithoutResponse else { return }
        pendingWrite = nil
        peripheral.writeValue(value, for: characteristic, type: .withoutResponse)
        pending.resume("ready")
    }
}

extension String {
    fileprivate func trimmingSuffix(_ suffix: String) -> Substring {
        hasSuffix(suffix) ? dropLast(suffix.count) : self[...]
    }
}
