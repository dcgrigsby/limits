import Foundation

/// One OpenDisplay seen during a scan.
public struct ODDiscoveredDevice: Sendable, Hashable, Identifiable {
    /// The CoreBluetooth peripheral identifier. It is assigned per Mac.
    public var identifier: UUID
    /// The advertised local name, else the peripheral's GAP name, if either is known.
    public var name: String?
    /// The strongest recent signal, in dBm. CoreBluetooth reports 127 when
    /// the value is unavailable; that is stored as nil.
    public var rssi: Int?
    /// The parsed OpenDisplay manufacturer payload, when there was one.
    public var advertisement: ODAdvertisement?
    public var reasons: ODMatchReasons
    public var lastSeen: Date

    public var id: UUID { identifier }

    /// The name to show: the device's name, or "OpenDisplay" and the start of its identifier.
    public var displayName: String {
        name ?? "OpenDisplay \(identifier.uuidString.prefix(8))"
    }
}

/// The OpenDisplay devices seen so far, keyed by CoreBluetooth identifier.
///
/// An advertisement and its scan response arrive as separate discoveries,
/// and either may lack the name or the manufacturer data, so a new sighting
/// keeps what an earlier one learned. Only matching peripherals are kept.
public struct ODDeviceRegistry: Sendable {
    private var entries: [UUID: ODDiscoveredDevice] = [:]

    public init() {}

    /// Records one discovery. Returns the device as now known, or nil when
    /// the peripheral is not an OpenDisplay (and was not one before).
    @discardableResult
    public mutating func record(
        identifier: UUID,
        peripheralName: String?,
        advertisement: ODScanAdvertisement,
        rssi: Int,
        at date: Date = Date()
    ) -> ODDiscoveredDevice? {
        let reasons = ODDeviceMatcher.reasons(advertisement, peripheralName: peripheralName)
        let previous = entries[identifier]
        guard !reasons.isEmpty || previous != nil else { return nil }

        let name = nonEmpty(advertisement.localName) ?? nonEmpty(peripheralName) ?? previous?.name
        let signal = rssi == 127 ? nil : rssi
        var device = previous ?? ODDiscoveredDevice(
            identifier: identifier, name: nil, rssi: nil, advertisement: nil, reasons: [], lastSeen: date)
        device.name = name
        device.rssi = signal ?? previous?.rssi
        device.advertisement = ODAdvertisement(advertisement) ?? previous?.advertisement
        device.reasons.formUnion(reasons)
        device.lastSeen = date
        entries[identifier] = device
        return device
    }

    public func device(_ identifier: UUID) -> ODDiscoveredDevice? { entries[identifier] }

    /// Every device, strongest signal first, then by name and identifier.
    public var devices: [ODDiscoveredDevice] {
        entries.values.sorted { a, b in
            let ra = a.rssi ?? Int.min, rb = b.rssi ?? Int.min
            if ra != rb { return ra > rb }
            if a.displayName != b.displayName { return a.displayName < b.displayName }
            return a.identifier.uuidString < b.identifier.uuidString
        }
    }

    public var isEmpty: Bool { entries.isEmpty }

    public enum ResolveError: Error, Equatable {
        case notFound(String)
        case ambiguous(String, [UUID])
    }

    /// Finds a device by its full identifier, by the start of its identifier
    /// (as `limits-cli devices` prints it), or by its exact name. Case is ignored.
    public func resolve(_ text: String) throws(ResolveError) -> ODDiscoveredDevice {
        let query = text.trimmingCharacters(in: .whitespaces)
        if let uuid = UUID(uuidString: query), let device = entries[uuid] { return device }
        let upper = query.uppercased()
        guard !upper.isEmpty else { throw .notFound(text) }
        let byName = entries.values.filter { $0.name?.uppercased() == upper }
        let byPrefix = entries.values.filter { $0.identifier.uuidString.hasPrefix(upper) }
        let candidates = byName.isEmpty ? byPrefix : byName
        switch candidates.count {
        case 1: return candidates[0]
        case 0: throw .notFound(text)
        default: throw .ambiguous(text, candidates.map(\.identifier).sorted { $0.uuidString < $1.uuidString })
        }
    }

    private func nonEmpty(_ text: String?) -> String? {
        guard let text, !text.isEmpty else { return nil }
        return text
    }
}
