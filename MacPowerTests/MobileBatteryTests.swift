import XCTest
@testable import MacPower

final class MobileBatteryTests: XCTestCase {
    func testParseKeepsPhoneAndChargingWatchIncludingFull() throws {
        let json = """
        {"schemaVersion":1,"devices":[
          {"id":"phone-1","kind":"phone","name":"  Ada 的 iPhone  ","percent":42,"charging":false},
          {"id":"phone-1/watch-1","kind":"watch","name":"Ada 的 Apple Watch","percent":100,"charging":true}
        ],"unavailable":[]}
        """.data(using: .utf8)!
        let snapshot = MobileBatteryParser.parse(json)
        XCTAssertFalse(snapshot.needsTrust)
        XCTAssertEqual(snapshot.devices.count, 2)
        XCTAssertEqual(snapshot.devices[0].displayName, "Ada 的 iPhone")
        XCTAssertEqual(snapshot.devices[0].symbolName, "iphone")
        XCTAssertEqual(snapshot.devices[0].percent, 42)
        XCTAssertFalse(snapshot.devices[0].isCharging)
        XCTAssertEqual(snapshot.devices[1].kind, .watch)
        XCTAssertEqual(snapshot.devices[1].symbolName, "applewatch")
        XCTAssertEqual(snapshot.devices[1].percent, 100)
        XCTAssertTrue(snapshot.devices[1].isCharging)
    }

    func testParseDropsInventedOrMalformedLevels() {
        let json = """
        {"schemaVersion":1,"devices":[
          {"id":"high","kind":"phone","name":"iPhone","percent":101,"charging":false},
          {"id":"low","kind":"phone","name":"iPhone","percent":-1,"charging":false},
          {"id":"float","kind":"phone","name":"iPhone","percent":80.5,"charging":false},
          {"id":"flag","kind":"phone","name":"iPhone","percent":true,"charging":false},
          {"id":"missing","kind":"phone","name":"iPhone","charging":true},
          {"id":"ok","kind":"phone","name":"iPhone","percent":0,"charging":true}
        ],"unavailable":[]}
        """.data(using: .utf8)!
        let snapshot = MobileBatteryParser.parse(json)
        XCTAssertEqual(snapshot.devices.map(\.id), ["ok"])
        XCTAssertEqual(snapshot.devices[0].percent, 0)
        XCTAssertTrue(snapshot.devices[0].isCharging)
    }

    func testParseKeepsIPadOnTheSameBatteryKeys() throws {
        let json = """
        {"schemaVersion":1,"devices":[
          {"id":"pad-1","kind":"pad","name":"Ada 的 iPad","percent":64,"charging":true,"external":true}
        ],"unavailable":[]}
        """.data(using: .utf8)!
        let device = try XCTUnwrap(MobileBatteryParser.parse(json).devices.first)
        XCTAssertEqual(device.kind, .pad)
        XCTAssertEqual(device.symbolName, "ipad")
        XCTAssertEqual(device.displayName, "Ada 的 iPad")
        XCTAssertEqual(device.percent, 64)
        XCTAssertTrue(device.isCharging)
        XCTAssertTrue(device.externalConnected)
    }

    func testParseKeepsIPodAndVisionWhenTheyPublishAPercent() throws {
        let json = """
        {"schemaVersion":1,"devices":[
          {"id":"pod-1","kind":"pod","name":"iPod touch","percent":40,"charging":false,"external":false},
          {"id":"vision-1","kind":"vision","percent":88,"charging":true,"external":true},
          {"id":"other-1","kind":"device","name":"Pack","percent":12,"charging":false,"external":true}
        ],"unavailable":[]}
        """.data(using: .utf8)!
        let devices = try XCTUnwrap(MobileBatteryParser.parse(json).devices)
        XCTAssertEqual(devices.map(\.kind), [.pod, .vision, .device])
        XCTAssertEqual(devices.map(\.symbolName), ["ipod", "visionpro", "battery.100"])
        XCTAssertEqual(devices[1].displayName, "Apple Vision")
        XCTAssertEqual(devices[2].displayName, "Pack")
    }

    func testTrustRequiredDoesNotBecomeABattery() {
        let json = """
        {"schemaVersion":1,"devices":[],"unavailable":[{"id":"abc","reason":"trust-required"}]}
        """.data(using: .utf8)!
        let snapshot = MobileBatteryParser.parse(json)
        XCTAssertTrue(snapshot.devices.isEmpty)
        XCTAssertTrue(snapshot.needsTrust)
    }

    func testHostIdentityMissingAlsoAsksForTrust() {
        let json = """
        {"schemaVersion":1,"devices":[],"unavailable":[{"id":"abc","reason":"host-identity-missing"}]}
        """.data(using: .utf8)!
        XCTAssertTrue(MobileBatteryParser.parse(json).needsTrust)
    }

    func testWrongSchemaIsEmpty() {
        let json = #"{"schemaVersion":2,"devices":[{"id":"a","kind":"phone","percent":10}]}"#.data(using: .utf8)!
        XCTAssertEqual(MobileBatteryParser.parse(json), .empty)
    }

    func testAppendingPutsDevicesOnTheLastRowWithoutDuplicating() {
        let phone = MobileBatteryDevice(id: "p", kind: .phone, name: "iPhone", percent: 10, isCharging: false)
        let watch = MobileBatteryDevice(id: "p/w", kind: .watch, name: "Watch", percent: 20, isCharging: true)
        let rows = MobileBatteryBoard.appending([phone, watch], to: [[.slot(.battery)], []])
        XCTAssertEqual(rows.count, 2)
        XCTAssertEqual(rows[0].map(\.id), ["slot:battery"])
        XCTAssertEqual(rows[1].map(\.mobileID), ["p", "p/w"])
        let again = MobileBatteryBoard.appending([phone], to: rows)
        XCTAssertEqual(again[1].map(\.mobileID), ["p", "p/w"])
    }

    func testSavedRingItemWithoutMobileIDStillDecodes() throws {
        let data = #"[{"slot":"battery"}]"#.data(using: .utf8)!
        let row = try JSONDecoder().decode([RingItem].self, from: data)
        XCTAssertEqual(row, [.slot(.battery)])
        XCTAssertNil(row[0].mobileID)
    }

    func testPhoneStaysForAMinuteAfterItDropsOut() {
        let phone = MobileBatteryDevice(id: "p", kind: .phone, name: "iPhone", percent: 80, isCharging: true)
        var seenAt: [String: Date] = [:]
        let now = Date()
        let first = MobileBatteryHold.apply(latest: [phone], previous: [], seenAt: &seenAt, now: now)
        XCTAssertEqual(first.map(\.id), ["p"])
        let held = MobileBatteryHold.apply(latest: [], previous: first, seenAt: &seenAt, now: now.addingTimeInterval(50))
        XCTAssertEqual(held.map(\.id), ["p"])
        let gone = MobileBatteryHold.apply(latest: [], previous: held, seenAt: &seenAt, now: now.addingTimeInterval(70))
        XCTAssertTrue(gone.isEmpty)
    }

    func testChargeBoltUsesSeparateStylesBelowAndAtFull() {
        XCTAssertEqual(
            ChargeBoltPolicy.style(percent: 80, charging: true, chargingStyle: .systemErase, fullStyle: .fullGreen),
            .systemErase
        )
        XCTAssertEqual(
            ChargeBoltPolicy.style(percent: 100, charging: true, chargingStyle: .systemWhite, fullStyle: .fullGreen),
            .fullGreen
        )
        XCTAssertEqual(
            ChargeBoltPolicy.style(percent: 100, charging: true, chargingStyle: .systemBlack, fullStyle: .custom),
            .custom
        )
        XCTAssertEqual(
            ChargeBoltPolicy.style(percent: 100, charging: true, chargingStyle: .systemWhite, fullStyle: .hidden),
            .hidden
        )
        XCTAssertEqual(
            ChargeBoltPolicy.style(percent: 40, charging: false, chargingStyle: .systemWhite, fullStyle: .fullGreen),
            .hidden
        )
    }

    func testIntegerChargingFlagsFromTheHelperStillMeanOnPower() throws {
        let json = """
        {"schemaVersion":1,"devices":[
          {"id":"phone-1","kind":"phone","name":"王邵言’s iPhone 15 Pro","percent":63,"charging":1,"external":1},
          {"id":"phone-1/watch-1","kind":"watch","name":"Watch","percent":100,"charging":0,"external":false}
        ],"unavailable":[]}
        """.data(using: .utf8)!
        let devices = MobileBatteryParser.parse(json).devices
        XCTAssertEqual(devices.map(\.id), ["phone-1", "phone-1/watch-1"])
        XCTAssertTrue(devices[0].isCharging)
        XCTAssertTrue(devices[0].externalConnected)
        XCTAssertTrue(devices[0].showsChargeBolt)
        XCTAssertFalse(devices[1].isCharging)
        XCTAssertFalse(devices[1].externalConnected)
        XCTAssertFalse(devices[1].showsChargeBolt)
        XCTAssertEqual(
            ChargeBoltPolicy.style(percent: devices[0].percent, charging: devices[0].isCharging, chargingStyle: .systemWhite, fullStyle: .fullGreen),
            .systemWhite
        )
    }

    func testPluggedInPhoneShowsEvenBeforeTheCellIsCharging() throws {
        let json = """
        {"schemaVersion":1,"devices":[
          {"id":"phone-1","kind":"phone","name":"iPhone","percent":80,"charging":false,"external":true}
        ],"unavailable":[]}
        """.data(using: .utf8)!
        let device = try XCTUnwrap(MobileBatteryParser.parse(json).devices.first)
        XCTAssertFalse(device.isCharging)
        XCTAssertTrue(device.externalConnected)
        XCTAssertTrue(device.showsChargeBolt)
        XCTAssertEqual(
            ChargeBoltPolicy.style(percent: device.percent, charging: device.externalConnected, chargingStyle: .systemWhite, fullStyle: .fullGreen),
            .systemWhite
        )
    }

    func testFullBatteryOnPowerShowsABoltWhenChargingIsFalse() throws {
        let json = """
        {"schemaVersion":1,"devices":[
          {"id":"phone-1","kind":"phone","name":"iPhone","percent":100,"charging":false,"external":false,"fullyCharged":true},
          {"id":"phone-2","kind":"phone","name":"Idle","percent":40,"charging":0,"external":0,"fullyCharged":0}
        ],"unavailable":[]}
        """.data(using: .utf8)!
        let devices = MobileBatteryParser.parse(json).devices
        XCTAssertTrue(devices[0].fullyCharged)
        XCTAssertFalse(devices[0].isCharging)
        XCTAssertTrue(devices[0].showsChargeBolt)
        XCTAssertFalse(devices[1].showsChargeBolt)
        XCTAssertEqual(
            ChargeBoltPolicy.style(percent: 100, charging: true, chargingStyle: .hidden, fullStyle: .hidden),
            .hidden
        )
        XCTAssertTrue(devices[0].showsChargeBolt)
    }
}
