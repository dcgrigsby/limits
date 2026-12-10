import CoreBluetooth
import Foundation
import LimitsCore
import Testing
@testable import LimitsBLE

@Suite("BLE device matching")
struct ODDeviceMatcherTests {
    @Test("A local name starting with OD matches without manufacturer data or service UUID")
    func byName() {
        let ad = ODScanAdvertisement(localName: "OD4F21A0")
        #expect(ODDeviceMatcher.reasons(ad) == .name)
    }

    @Test("The cached GAP name counts when the advertisement has no name")
    func byPeripheralName() {
        #expect(ODDeviceMatcher.reasons(ODScanAdvertisement(), peripheralName: "OD4F21A0") == .name)
    }

    @Test("Company 0x2446 matches without a name or service UUID")
    func byManufacturer() {
        let ad = ODScanAdvertisement(manufacturerData: manufacturerData(company: 0x2446, v1Payload()))
        #expect(ODDeviceMatcher.reasons(ad) == .manufacturerData)
    }

    @Test("A listed 0x2446 service matches too")
    func byService() {
        let ad = ODScanAdvertisement(serviceUUIDs: ["2446"])
        #expect(ODDeviceMatcher.reasons(ad) == .service)
    }

    @Test("Every reason is reported")
    func allReasons() {
        let ad = ODScanAdvertisement(
            localName: "OD01", manufacturerData: manufacturerData(company: 0x2446, []), serviceUUIDs: ["2446"])
        #expect(ODDeviceMatcher.reasons(ad) == [.name, .manufacturerData, .service])
    }

    // Seen in a real scan next to the development Mac.
    @Test(
        "Other devices do not match",
        arguments: [
            ODScanAdvertisement(localName: "velotric_774A", manufacturerData: manufacturerData(company: 0x0059, [1, 2])),
            ODScanAdvertisement(manufacturerData: manufacturerData(company: 0x004C, [0x10, 0x05])),
            ODScanAdvertisement(localName: "[TV] Samsung 8 Series (65)", manufacturerData: manufacturerData(company: 0x0075, [])),
            ODScanAdvertisement(localName: "Odyssey"),  // the prefix is "OD", case and all
            ODScanAdvertisement(localName: "XOD12"),
            ODScanAdvertisement(manufacturerData: Data([0x46])),  // too short for a company ID
            ODScanAdvertisement(manufacturerData: manufacturerData(company: 0x4624, [])),  // byte order matters
            ODScanAdvertisement(serviceUUIDs: ["180F"]),
            ODScanAdvertisement(),
        ])
    func nonMatches(ad: ODScanAdvertisement) {
        #expect(!ODDeviceMatcher.matches(ad))
        #expect(!ODDeviceMatcher.matches(ad, peripheralName: "Dan's iPhone"))
    }
}

@Suite("BLE device registry")
struct ODDeviceRegistryTests {
    static let a = UUID(uuidString: "4EAFC1D9-0000-4000-8000-000000000001")!
    static let b = UUID(uuidString: "D3D41994-0000-4000-8000-000000000002")!
    static let c = UUID(uuidString: "4EAF0000-0000-4000-8000-000000000003")!
    static let t0 = Date(timeIntervalSince1970: 1_796_900_000)

    static let odData = manufacturerData(company: 0x2446, v1Payload(millivolts: 3300))

    @Test("Peripherals that are not OpenDisplays are not recorded")
    func ignoresOthers() {
        var registry = ODDeviceRegistry()
        let seen = registry.record(
            identifier: Self.a, peripheralName: "velotric_774A",
            advertisement: ODScanAdvertisement(localName: "velotric_774A"), rssi: -40)
        #expect(seen == nil)
        #expect(registry.isEmpty)
    }

    @Test("Advertisement and scan response merge under one identifier")
    func mergesSightings() throws {
        var registry = ODDeviceRegistry()
        // The advertisement carries the manufacturer data, the scan response the name.
        registry.record(
            identifier: Self.a, peripheralName: nil,
            advertisement: ODScanAdvertisement(manufacturerData: Self.odData), rssi: -60, at: Self.t0)
        registry.record(
            identifier: Self.a, peripheralName: nil,
            advertisement: ODScanAdvertisement(localName: "OD12AB34"), rssi: 127, at: Self.t0 + 1)
        // A later advertisement with neither still belongs to the known device.
        registry.record(
            identifier: Self.a, peripheralName: nil, advertisement: ODScanAdvertisement(), rssi: -58, at: Self.t0 + 2)

        #expect(registry.devices.count == 1)
        let device = try #require(registry.device(Self.a))
        #expect(device.name == "OD12AB34")
        #expect(device.rssi == -58)
        #expect(device.advertisement?.batteryMillivolts == 3300)
        #expect(device.reasons == [.name, .manufacturerData])
        #expect(device.lastSeen == Self.t0 + 2)
    }

    @Test("RSSI 127 means unavailable and keeps the last reading")
    func unavailableRSSI() {
        var registry = ODDeviceRegistry()
        let first = registry.record(
            identifier: Self.a, peripheralName: "OD01", advertisement: ODScanAdvertisement(), rssi: 127)
        #expect(first?.rssi == nil)
        registry.record(identifier: Self.a, peripheralName: "OD01", advertisement: ODScanAdvertisement(), rssi: -70)
        registry.record(identifier: Self.a, peripheralName: "OD01", advertisement: ODScanAdvertisement(), rssi: 127)
        #expect(registry.device(Self.a)?.rssi == -70)
    }

    @Test("Devices list strongest signal first")
    func ordering() {
        var registry = ODDeviceRegistry()
        registry.record(identifier: Self.a, peripheralName: "OD-far", advertisement: ODScanAdvertisement(), rssi: -90)
        registry.record(identifier: Self.b, peripheralName: "OD-near", advertisement: ODScanAdvertisement(), rssi: -45)
        registry.record(identifier: Self.c, peripheralName: "OD-unknown", advertisement: ODScanAdvertisement(), rssi: 127)
        #expect(registry.devices.map(\.identifier) == [Self.b, Self.a, Self.c])
    }

    @Test("A device with no name shows the start of its identifier")
    func displayName() {
        var registry = ODDeviceRegistry()
        let device = registry.record(
            identifier: Self.a, peripheralName: nil,
            advertisement: ODScanAdvertisement(manufacturerData: Self.odData), rssi: -50)
        #expect(device?.displayName == "OpenDisplay 4EAFC1D9")
    }

    @Test("Resolve takes a full identifier, a unique prefix or an exact name")
    func resolve() throws {
        var registry = ODDeviceRegistry()
        registry.record(identifier: Self.a, peripheralName: "OD-desk", advertisement: ODScanAdvertisement(), rssi: -50)
        registry.record(identifier: Self.b, peripheralName: "OD-shelf", advertisement: ODScanAdvertisement(), rssi: -50)
        registry.record(identifier: Self.c, peripheralName: "OD-wall", advertisement: ODScanAdvertisement(), rssi: -50)

        #expect(try registry.resolve(Self.a.uuidString).identifier == Self.a)
        #expect(try registry.resolve(Self.b.uuidString.lowercased()).identifier == Self.b)
        #expect(try registry.resolve("d3d4").identifier == Self.b)
        #expect(try registry.resolve("od-wall").identifier == Self.c)
        #expect(throws: ODDeviceRegistry.ResolveError.ambiguous("4EAF", [Self.c, Self.a].sorted { $0.uuidString < $1.uuidString })) {
            try registry.resolve("4EAF")
        }
        #expect(throws: ODDeviceRegistry.ResolveError.notFound("OD-garage")) { try registry.resolve("OD-garage") }
        #expect(throws: ODDeviceRegistry.ResolveError.notFound(" ")) { try registry.resolve(" ") }
        let unseen = UUID().uuidString
        #expect(throws: ODDeviceRegistry.ResolveError.notFound(unseen)) { try registry.resolve(unseen) }
    }
}

@Suite("BLE write sizing")
struct ODBLEWritesTests {
    @Test(
        "DATA chunks are min(230, maximumWriteValueLength - 2)",
        arguments: [(512, 230), (244, 230), (232, 230), (231, 229), (182, 180), (20, 18), (2, 1), (0, 1)])
    func chunkSize(maximum: Int, expected: Int) {
        #expect(ODBLEWrites.dataChunkSize(maximumWriteValueLength: maximum) == expected)
    }

    @Test("A full chunk plus its opcode fits the write it is sized for")
    func chunkFits() throws {
        for maximum in [20, 100, 182, 232, 512] {
            let size = ODBLEWrites.dataChunkSize(maximumWriteValueLength: maximum)
            let command = ODCommand.directWriteData(Data(repeating: 0xAA, count: size))
            #expect(command.encoded.count <= max(maximum, 3))
        }
    }

    static let data = ODCommand.directWriteData(Data([1, 2, 3])).encoded
    static let start = ODCommand.directWriteStart(compressed: nil).encoded
    static let end = ODCommand.directWriteEnd(.full).encoded

    @Test("DATA goes without response when allowed; other commands wait for the ATT confirmation")
    func writeTypes() {
        let both: CBCharacteristicProperties = [.write, .writeWithoutResponse, .notify]
        #expect(ODBLEWrites.writeType(for: Self.data, properties: both) == .withoutResponse)
        #expect(ODBLEWrites.writeType(for: Self.start, properties: both) == .withResponse)
        #expect(ODBLEWrites.writeType(for: Self.end, properties: both) == .withResponse)
        #expect(ODBLEWrites.writeType(for: ODCommand.configRead.encoded, properties: both) == .withResponse)
    }

    @Test("A characteristic with one write type gets that type for everything")
    func singleWriteType() {
        let withOnly: CBCharacteristicProperties = [.write, .notify]
        #expect(ODBLEWrites.writeType(for: Self.data, properties: withOnly) == .withResponse)
        let withoutOnly: CBCharacteristicProperties = [.writeWithoutResponse, .notify]
        #expect(ODBLEWrites.writeType(for: Self.start, properties: withoutOnly) == .withoutResponse)
        #expect(ODBLEWrites.writeType(for: Self.data, properties: withoutOnly) == .withoutResponse)
    }

    @Test("Only 00 71 is a DATA write")
    func dataDetection() {
        #expect(ODBLEWrites.isDataChunk(Self.data))
        #expect(!ODBLEWrites.isDataChunk(Self.start))
        #expect(!ODBLEWrites.isDataChunk(Data([0x00])))
        #expect(!ODBLEWrites.isDataChunk(Data([0x01, 0x71])))
        #expect(ODBLEWrites.isDataChunk(Data([0xFF, 0x00, 0x71]).dropFirst()))  // a slice
    }
}
