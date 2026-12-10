import CoreBluetooth
import Foundation

/// Bluetooth problems a user can act on, in plain language.
public enum ODBLEError: Error, Equatable, Sendable, CustomStringConvertible {
    /// Limits (or the terminal running limits-cli) may not use Bluetooth.
    case unauthorized
    /// This Mac has no Bluetooth LE.
    case unsupported
    case poweredOff
    /// Bluetooth did not become ready in time.
    case notReady
    /// No OpenDisplay with this identifier was seen.
    case deviceNotFound(UUID)
    case connectFailed(String)
    case timedOut(String)
    case serviceNotFound
    case characteristicNotFound
    case notificationsFailed(String)
    case writeFailed(String)
    case disconnected

    public var description: String {
        switch self {
        case .unauthorized:
            "Bluetooth access is denied. Allow it in System Settings > Privacy & Security > Bluetooth."
        case .unsupported: "This Mac does not support Bluetooth LE."
        case .poweredOff: "Bluetooth is off. Turn it on in Control Center or System Settings."
        case .notReady: "Bluetooth did not become ready."
        case .deviceNotFound(let id): "No OpenDisplay \(id.uuidString) was seen nearby."
        case .connectFailed(let detail): "Could not connect to the display: \(detail)."
        case .timedOut(let step): "The display did not answer in time (\(step))."
        case .serviceNotFound: "The device has no OpenDisplay service (0x2446)."
        case .characteristicNotFound: "The device's OpenDisplay service has no 0x2446 characteristic."
        case .notificationsFailed(let detail): "The display refused notifications: \(detail)."
        case .writeFailed(let detail): "A Bluetooth write failed: \(detail)."
        case .disconnected: "The display disconnected."
        }
    }
}

/// Owns the `CBCentralManager`: Bluetooth state, scanning, the device
/// registry, and the connections of its `ODBLETransport`s. One per process.
///
/// All CoreBluetooth calls and all state live on `queue`.
public final class ODBLECentral: NSObject, @unchecked Sendable {
    let queue: DispatchQueue
    private var manager: CBCentralManager!
    private let pending: BLEPendingOperations
    private var registry = ODDeviceRegistry()
    private var peripherals: [UUID: CBPeripheral] = [:]
    /// The transport waiting on, or holding, each connection.
    private var links: [UUID: ODBLETransport] = [:]
    private var scanClients = 0

    public override init() {
        let queue = DispatchQueue(label: "com.limits.ble.central")
        self.queue = queue
        pending = BLEPendingOperations(queue: queue)
        super.init()
        queue.sync {
            manager = CBCentralManager(
                delegate: self, queue: queue,
                options: [CBCentralManagerOptionShowPowerAlertKey: false])
        }
    }

    /// The app's (or the terminal's) Bluetooth permission.
    public static var authorization: CBManagerAuthorization { CBCentralManager.authorization }

    /// Waits until Bluetooth is on. Throws at once when it is off, denied or
    /// missing, and `.notReady` after `timeout` while it stays unknown.
    public func waitUntilPoweredOn(timeout: Duration = .seconds(10)) async throws {
        try await pending.wait("poweredOn", timeout: timeout, timeoutError: ODBLEError.notReady) { [self] in
            checkState()
        }
    }

    /// Scans for `duration` and returns every OpenDisplay seen so far.
    ///
    /// The scan does not filter on service 0x2446, because many builds do not
    /// put the service UUID in their advertisement; `ODDeviceMatcher` decides.
    public func scan(for duration: Duration) async throws -> [ODDiscoveredDevice] {
        try await waitUntilPoweredOn()
        queue.sync { startScanning() }
        defer { queue.sync { stopScanning() } }
        try await Task.sleep(for: duration)
        return queue.sync { registry.devices }
    }

    /// The devices seen so far.
    public var devices: [ODDiscoveredDevice] { queue.sync { registry.devices } }

    /// Finds a device by identifier, identifier prefix or name among those
    /// seen so far.
    public func resolve(_ text: String) throws(ODDeviceRegistry.ResolveError) -> ODDiscoveredDevice {
        let registry = queue.sync { self.registry }
        return try registry.resolve(text)
    }

    /// A transport for the device with this identifier. Nothing happens on
    /// the radio until the uploader calls `connect()`.
    public func transport(for identifier: UUID, timing: ODBLETransport.Timing = .standard) -> ODBLETransport {
        ODBLETransport(identifier: identifier, central: self, timing: timing)
    }

    // MARK: For ODBLETransport (on `queue` unless noted)

    /// Makes sure CoreBluetooth has a `CBPeripheral` for `identifier`: from
    /// this process's scans, from CoreBluetooth's memory of known peripherals,
    /// or by scanning up to `timeout` until it advertises. Throws
    /// `ODBLEError.deviceNotFound` when it does not. `ODBLETransport.connect()`
    /// calls it too; calling it first just fails sooner. Not on the queue.
    public func locate(_ identifier: UUID, timeout: Duration = ODBLETransport.Timing.standard.locate) async throws {
        try await waitUntilPoweredOn()
        let known = queue.sync { () -> Bool in
            if peripherals[identifier] != nil { return true }
            if let peripheral = manager.retrievePeripherals(withIdentifiers: [identifier]).first {
                peripherals[identifier] = peripheral
                return true
            }
            return false
        }
        if known { return }
        queue.sync { startScanning() }
        defer { queue.sync { stopScanning() } }
        try await pending.wait(
            "seen:\(identifier.uuidString)", timeout: timeout,
            timeoutError: ODBLEError.deviceNotFound(identifier)
        ) { [self] in
            if peripherals[identifier] != nil { pending.resume("seen:\(identifier.uuidString)") }
        }
    }

    func peripheral(_ identifier: UUID) -> CBPeripheral? { peripherals[identifier] }

    func connect(_ peripheral: CBPeripheral, for link: ODBLETransport) {
        links[peripheral.identifier] = link
        manager.connect(peripheral)
    }

    func cancelConnection(_ peripheral: CBPeripheral) {
        manager.cancelPeripheralConnection(peripheral)
    }

    func release(_ link: ODBLETransport) {
        if links[link.identifier] === link { links[link.identifier] = nil }
    }

    // MARK: Private

    private func startScanning() {
        scanClients += 1
        if scanClients == 1, manager.state == .poweredOn {
            manager.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
        }
    }

    private func stopScanning() {
        scanClients = max(0, scanClients - 1)
        if scanClients == 0, manager.state == .poweredOn { manager.stopScan() }
    }

    private func checkState() {
        switch manager.state {
        case .poweredOn: pending.resume("poweredOn")
        case .unauthorized: pending.resume("poweredOn", with: .failure(ODBLEError.unauthorized))
        case .unsupported: pending.resume("poweredOn", with: .failure(ODBLEError.unsupported))
        case .poweredOff: pending.resume("poweredOn", with: .failure(ODBLEError.poweredOff))
        case .unknown, .resetting: break
        @unknown default: break
        }
    }
}

extension ODBLECentral: CBCentralManagerDelegate {
    public func centralManagerDidUpdateState(_ central: CBCentralManager) {
        checkState()
        if central.state == .poweredOn {
            if scanClients > 0 {
                central.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
            }
        } else {
            // Turning Bluetooth off drops every link without didDisconnect.
            for link in links.values { link.linkLost(ODBLEError.poweredOff) }
            links.removeAll()
        }
    }

    public func centralManager(
        _ central: CBCentralManager,
        didDiscover peripheral: CBPeripheral,
        advertisementData: [String: Any],
        rssi RSSI: NSNumber
    ) {
        let advertisement = ODScanAdvertisement(advertisementData)
        guard registry.record(
            identifier: peripheral.identifier, peripheralName: peripheral.name,
            advertisement: advertisement, rssi: RSSI.intValue) != nil
        else { return }
        peripherals[peripheral.identifier] = peripheral
        pending.resume("seen:\(peripheral.identifier.uuidString)")
    }

    public func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        links[peripheral.identifier]?.didConnect()
    }

    public func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: (any Error)?) {
        links[peripheral.identifier]?.didFailToConnect(error)
    }

    public func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: (any Error)?) {
        links[peripheral.identifier]?.linkLost(error.map { ODBLEError.connectFailed($0.localizedDescription) } ?? .disconnected)
    }
}
