import CoreBluetooth
import Foundation
import Testing
@testable import LimitsBLE

/// Manufacturer data as CoreBluetooth delivers it: company ID (LE) then payload.
func manufacturerData(company: UInt16, _ payload: [UInt8]) -> Data {
    Data([UInt8(company & 0xFF), UInt8(company >> 8)] + payload)
}

/// A v1 payload: 11 dynamic bytes, temperature, battery (10 mV units, 9 bits), status.
func v1Payload(
    dynamic: [UInt8] = Array(1...11), celsius: Double = 21.5, millivolts: Int = 3000,
    reboot: Bool = false, claimMode: Bool = false, sessionRequired: Bool = false, loop: Int = 5
) -> [UInt8] {
    let units = millivolts / 10
    var status = UInt8(units >> 8 & 0x01)
    if reboot { status |= 0x02 }
    if claimMode { status |= 0x04 }
    if sessionRequired { status |= 0x08 }
    status |= UInt8(loop & 0x0F) << 4
    return dynamic + [UInt8((celsius + 40) * 2), UInt8(units & 0xFF), status]
}

@Suite("BLE advertisement parsing")
struct ODAdvertisementTests {
    @Test("A v1 payload gives battery, temperature, loop counter and flags")
    func v1() throws {
        let ad = try #require(ODAdvertisement(payload: Data(v1Payload(reboot: true))))
        #expect(ad.format == .v1)
        #expect(ad.batteryMillivolts == 3000)  // 300 units: needs the 9th bit
        #expect(ad.temperatureCelsius == 21.5)
        #expect(ad.loopCounter == 5)
        #expect(ad.rebootFlag == true)
        #expect(ad.claimMode == false)
        #expect(ad.sessionRequired == false)
        #expect(ad.dynamicData == Data(1...11))
        #expect(!ad.isUnconfigured)
    }

    @Test("Status bits 2 and 3 are claim mode and session required")
    func securityFlags() throws {
        let claim = try #require(ODAdvertisement(payload: Data(v1Payload(claimMode: true))))
        #expect(claim.claimMode == true)
        #expect(claim.sessionRequired == false)
        let claimed = try #require(ODAdvertisement(payload: Data(v1Payload(sessionRequired: true))))
        #expect(claimed.claimMode == false)
        #expect(claimed.sessionRequired == true)
    }

    @Test("A battery below 2.56 V leaves the 9th bit clear")
    func lowBattery() throws {
        let ad = try #require(ODAdvertisement(payload: Data(v1Payload(millivolts: 2100))))
        #expect(ad.batteryMillivolts == 2100)
    }

    @Test("Dynamic bytes all 0xFF mean no drivable display")
    func unconfigured() throws {
        let ad = try #require(ODAdvertisement(payload: Data(v1Payload(dynamic: Array(repeating: 0xFF, count: 11)))))
        #expect(ad.isUnconfigured)
    }

    @Test("A legacy payload needs its 7-byte signature")
    func legacy() throws {
        let payload = ODAdvertisement.legacyPrefix + [0x1C, 0x0C, 0xFB, 7]  // 3100 mV, -5 °C, loop 7
        let ad = try #require(ODAdvertisement(payload: Data(payload)))
        #expect(ad.format == .legacy)
        #expect(ad.batteryMillivolts == 3100)
        #expect(ad.temperatureCelsius == -5)
        #expect(ad.loopCounter == 7)
        #expect(ad.claimMode == nil)
        #expect(ad.sessionRequired == nil)

        var wrong = payload
        wrong[0] = 0x03
        #expect(ODAdvertisement(payload: Data(wrong)) == nil)
    }

    @Test("A payload that still carries the company ID is accepted, as py-opendisplay does")
    func companyIDIncluded() throws {
        let withID = try #require(ODAdvertisement(payload: manufacturerData(company: 0x2446, v1Payload())))
        #expect(withID == ODAdvertisement(payload: Data(v1Payload())))
        let legacy = ODAdvertisement.legacyPrefix + [0x1C, 0x0C, 0x15, 1]
        #expect(ODAdvertisement(payload: manufacturerData(company: 0x2446, legacy))?.format == .legacy)
    }

    @Test("Short or unknown payloads are rejected", arguments: [0, 1, 10, 12, 13])
    func tooShort(length: Int) {
        #expect(ODAdvertisement(payload: Data(repeating: 0x00, count: length)) == nil)
    }

    @Test("The advertisement's manufacturer data is parsed only for company 0x2446")
    func fromScanAdvertisement() {
        let od = ODScanAdvertisement(manufacturerData: manufacturerData(company: 0x2446, v1Payload()))
        #expect(od.companyID == 0x2446)
        #expect(ODAdvertisement(od)?.batteryMillivolts == 3000)

        let apple = ODScanAdvertisement(manufacturerData: manufacturerData(company: 0x004C, v1Payload()))
        #expect(apple.companyID == 0x004C)
        #expect(apple.openDisplayPayload == nil)
        #expect(ODAdvertisement(apple) == nil)
    }

    @Test("CoreBluetooth's advertisement dictionary is read by its keys")
    func dictionary() {
        let ad = ODScanAdvertisement([
            CBAdvertisementDataLocalNameKey: "OD1A2B3C",
            CBAdvertisementDataManufacturerDataKey: manufacturerData(company: 0x2446, v1Payload()),
            CBAdvertisementDataServiceUUIDsKey: [CBUUID(string: "180F")],
            CBAdvertisementDataOverflowServiceUUIDsKey: [CBUUID(string: "2446")],
            CBAdvertisementDataIsConnectable: NSNumber(value: true),
        ])
        #expect(ad.localName == "OD1A2B3C")
        #expect(ad.companyID == 0x2446)
        #expect(ad.serviceUUIDs == ["180F", "2446"])
        #expect(ad.listsOpenDisplayService)
        #expect(ad.isConnectable == true)

        let empty = ODScanAdvertisement([:])
        #expect(empty == ODScanAdvertisement())
        #expect(empty.companyID == nil)
    }
}
