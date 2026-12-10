import CoreBluetooth
import Foundation
import LimitsCore

// Discovery for OpenDisplay devices: what an advertisement says and whether
// it comes from an OpenDisplay. Nothing here talks to Bluetooth, so the tests
// can drive it with plain dictionaries. Sources: Firmware_Unified
// shared/protocol/opendisplay_protocol.h (GATT 0x2446) and py-opendisplay's
// opendisplay/models/advertisement.py and discovery.py.

/// The OpenDisplay GATT identifiers and manufacturer ID.
public enum ODBLEIdentifiers {
    /// The 16-bit OpenDisplay number: the service, the characteristic and
    /// the Bluetooth SIG company ID in the manufacturer data all use it.
    public static let number: UInt16 = 0x2446
    public static var service: CBUUID { CBUUID(string: "2446") }
    public static var characteristic: CBUUID { CBUUID(string: "2446") }
    public static let companyID: UInt16 = number
    /// The advertised names of OpenDisplay firmware start with this.
    public static let namePrefix = "OD"
}

/// The advertisement fields Limits uses, copied out of CoreBluetooth's
/// dictionary so they can cross threads and be built in tests.
public struct ODScanAdvertisement: Sendable, Hashable {
    /// `CBAdvertisementDataLocalNameKey`.
    public var localName: String?
    /// `CBAdvertisementDataManufacturerDataKey`: the company ID (2 bytes,
    /// little-endian) followed by the company's payload.
    public var manufacturerData: Data?
    /// `CBAdvertisementDataServiceUUIDsKey`, as uppercase UUID strings.
    public var serviceUUIDs: [String]
    /// `CBAdvertisementDataIsConnectable`, when present.
    public var isConnectable: Bool?

    public init(localName: String? = nil, manufacturerData: Data? = nil, serviceUUIDs: [String] = [], isConnectable: Bool? = nil) {
        self.localName = localName
        self.manufacturerData = manufacturerData
        self.serviceUUIDs = serviceUUIDs
        self.isConnectable = isConnectable
    }

    /// Reads the dictionary `centralManager(_:didDiscover:advertisementData:rssi:)` gets.
    public init(_ dictionary: [String: Any]) {
        localName = dictionary[CBAdvertisementDataLocalNameKey] as? String
        manufacturerData = dictionary[CBAdvertisementDataManufacturerDataKey] as? Data
        let services = dictionary[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID] ?? []
        let overflow = dictionary[CBAdvertisementDataOverflowServiceUUIDsKey] as? [CBUUID] ?? []
        serviceUUIDs = (services + overflow).map { $0.uuidString.uppercased() }
        isConnectable = (dictionary[CBAdvertisementDataIsConnectable] as? NSNumber)?.boolValue
    }

    /// The company ID at the start of the manufacturer data.
    public var companyID: UInt16? {
        guard let data = manufacturerData, data.count >= 2 else { return nil }
        let bytes = [UInt8](data.prefix(2))
        return UInt16(bytes[0]) | UInt16(bytes[1]) << 8
    }

    /// The manufacturer payload after the company ID, when the company is OpenDisplay.
    public var openDisplayPayload: Data? {
        guard companyID == ODBLEIdentifiers.companyID, let data = manufacturerData else { return nil }
        return Data(data.dropFirst(2))
    }

    /// True when the advertisement lists the OpenDisplay service.
    public var listsOpenDisplayService: Bool {
        let service = ODBLEIdentifiers.service.uuidString.uppercased()
        return serviceUUIDs.contains(service)
    }
}

/// Why a peripheral counts as an OpenDisplay. Any one reason is enough.
public struct ODMatchReasons: OptionSet, Sendable, Hashable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }

    /// The advertised (or cached GAP) name starts with "OD".
    public static let name = ODMatchReasons(rawValue: 1 << 0)
    /// The manufacturer data carries company ID 0x2446.
    public static let manufacturerData = ODMatchReasons(rawValue: 1 << 1)
    /// The advertisement lists service 0x2446.
    public static let service = ODMatchReasons(rawValue: 1 << 2)
}

/// Decides whether a discovered peripheral is an OpenDisplay.
///
/// The plan's rule: match on a local name starting with "OD" or on
/// manufacturer data with company 0x2446, *without requiring* the service
/// UUID in the advertisement (many builds leave it out to save space). A
/// peripheral that does list service 0x2446 matches too.
public enum ODDeviceMatcher {
    /// The reasons this advertisement matches, empty when it does not.
    /// `peripheralName` is `CBPeripheral.name`, the GAP name CoreBluetooth
    /// may have cached from an earlier connection or a scan response.
    public static func reasons(_ advertisement: ODScanAdvertisement, peripheralName: String? = nil) -> ODMatchReasons {
        var reasons: ODMatchReasons = []
        if [advertisement.localName, peripheralName].contains(where: { $0?.hasPrefix(ODBLEIdentifiers.namePrefix) == true }) {
            reasons.insert(.name)
        }
        if advertisement.companyID == ODBLEIdentifiers.companyID { reasons.insert(.manufacturerData) }
        if advertisement.listsOpenDisplayService { reasons.insert(.service) }
        return reasons
    }

    public static func matches(_ advertisement: ODScanAdvertisement, peripheralName: String? = nil) -> Bool {
        !reasons(advertisement, peripheralName: peripheralName).isEmpty
    }
}

/// The OpenDisplay manufacturer payload: battery, chip temperature and
/// status flags, broadcast without a connection.
///
/// Two layouts exist (company ID already removed):
/// - legacy, 11 bytes: 7 fixed bytes `02 36 00 6c 00 c3 01`, battery mV
///   (UInt16 LE), temperature (Int8 °C), loop counter;
/// - v1 (firmware 1.0+), 14 bytes: 11 dynamic bytes, temperature as
///   `(°C + 40) * 2`, battery in 10 mV units (9 bits: byte 12 plus bit 0 of
///   byte 13), and a status byte (bit 1 reboot, bit 2 claim mode, bit 3
///   session required, bits 4-7 loop counter).
public struct ODAdvertisement: Sendable, Hashable {
    public enum Format: String, Sendable, Hashable {
        case legacy
        case v1
    }

    public static let legacyLength = 11
    public static let v1Length = 14
    public static let legacyPrefix: [UInt8] = [0x02, 0x36, 0x00, 0x6C, 0x00, 0xC3, 0x01]

    public var format: Format
    public var batteryMillivolts: Int
    public var temperatureCelsius: Double
    public var loopCounter: Int
    /// v1 only: the device rebooted recently.
    public var rebootFlag: Bool?
    /// v1 only: firmware 3.0 is in claim mode (being set up).
    public var claimMode: Bool?
    /// v1 only: firmware 3.0 is claimed, so commands need an encrypted session.
    /// 2.x firmware does not set it reliably, so `false` proves nothing there.
    public var sessionRequired: Bool?
    /// v1 only: the 11 dynamic bytes (buttons, sensors).
    public var dynamicData: Data

    /// Parses the payload after the company ID. A payload that still starts
    /// with the company ID (13 or 16 bytes) is accepted too, as py-opendisplay
    /// does. Returns nil for anything it cannot read.
    public init?(payload: Data) {
        var bytes = [UInt8](payload)
        let companyLE: [UInt8] = [UInt8(ODBLEIdentifiers.companyID & 0xFF), UInt8(ODBLEIdentifiers.companyID >> 8)]
        if [Self.legacyLength + 2, Self.v1Length + 2].contains(bytes.count), Array(bytes.prefix(2)) == companyLE {
            bytes.removeFirst(2)
        }
        if bytes.count >= Self.v1Length {
            let status = bytes[13]
            format = .v1
            dynamicData = Data(bytes[0..<11])
            temperatureCelsius = Double(bytes[11]) / 2 - 40
            batteryMillivolts = (Int(bytes[12]) | Int(status & 0x01) << 8) * 10
            rebootFlag = status & 0x02 != 0
            claimMode = status & 0x04 != 0
            sessionRequired = status & 0x08 != 0
            loopCounter = Int(status >> 4)
        } else if bytes.count >= Self.legacyLength, Array(bytes.prefix(7)) == Self.legacyPrefix {
            format = .legacy
            dynamicData = Data()
            batteryMillivolts = Int(bytes[7]) | Int(bytes[8]) << 8
            temperatureCelsius = Double(Int8(bitPattern: bytes[9]))
            loopCounter = Int(bytes[10])
            rebootFlag = nil
            claimMode = nil
            sessionRequired = nil
        } else {
            return nil
        }
    }

    /// Parses the manufacturer data of an advertisement, when it is OpenDisplay's.
    public init?(_ advertisement: ODScanAdvertisement) {
        guard let payload = advertisement.openDisplayPayload else { return nil }
        self.init(payload: payload)
    }

    /// v1 only: the firmware fills the dynamic bytes with 0xFF when it has no
    /// drivable display (no config, or no display in it).
    public var isUnconfigured: Bool {
        format == .v1 && dynamicData == Data(repeating: 0xFF, count: 11)
    }
}

/// Write sizes and write types for the OpenDisplay characteristic.
public enum ODBLEWrites {
    /// The DATA payload per write: the smaller of 230 and
    /// `maximumWriteValueLength(for: .withoutResponse) - 2` (the opcode takes
    /// 2 bytes), and at least 1.
    public static func dataChunkSize(maximumWriteValueLength: Int) -> Int {
        max(1, min(ODFrameEncoder.maxDataChunk, maximumWriteValueLength - 2))
    }

    /// DATA chunks (`00 71`) go as write-without-response when the
    /// characteristic allows it, as py-opendisplay sends them: the reply
    /// notification already paces them. Every other command waits for the
    /// ATT write confirmation. A characteristic with only one write type
    /// gets that type.
    public static func writeType(for value: Data, properties: CBCharacteristicProperties) -> CBCharacteristicWriteType {
        let canWithout = properties.contains(.writeWithoutResponse)
        let canWith = properties.contains(.write)
        if canWithout && (!canWith || isDataChunk(value)) { return .withoutResponse }
        return .withResponse
    }

    /// True for a `0x0071` DATA write.
    public static func isDataChunk(_ value: Data) -> Bool {
        value.count >= 2 && value[value.startIndex] == 0x00 && value[value.startIndex + 1] == 0x71
    }
}

