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

    func testRemovedPhoneStaysOutOfTheLayout() {
        let suite = "MacPower.MobileRingLayout.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        let settings = AppSettings(defaults: defaults)
        let phone = MobileBatteryDevice(id: "phone", kind: .phone, name: "iPhone 15 Pro", percent: 80, isCharging: true)
        let watch = MobileBatteryDevice(id: "watch", kind: .watch, name: "Watch", percent: 40, isCharging: false)
        settings.adoptMobileDevices([phone, watch])
        let saved = settings.ringRows.flatMap { $0.compactMap(\.mobileID) }
        XCTAssertEqual(saved, ["phone", "watch"])
        settings.removeMobileRing(id: "phone")
        settings.adoptMobileDevices([phone, watch])
        XCTAssertFalse(settings.ringRows.flatMap { $0 }.contains { $0.mobileID == "phone" })
        XCTAssertTrue(settings.mobileRings.first { $0.id == "phone" }?.hidden == true)
        let shown = settings.displayedRingRows(seen: [], mobile: [phone, watch])
        XCTAssertEqual(shown.flatMap { $0.compactMap(\.mobileID) }, ["watch"])
        settings.showMobileRing(id: "phone", inRow: 0)
        XCTAssertTrue(settings.ringRows.flatMap { $0 }.contains { $0.mobileID == "phone" })
        let again = AppSettings(defaults: defaults)
        XCTAssertTrue(again.mobileRings.contains { $0.id == "watch" && !$0.hidden })
        defaults.removePersistentDomain(forName: suite)
    }

    func testDisconnectedPhoneStaysInSettingsButLeavesThePanel() {
        let suite = "MacPower.MobileRingHidden.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        let settings = AppSettings(defaults: defaults)
        let phone = MobileBatteryDevice(id: "phone", kind: .phone, name: "iPhone", percent: 10, isCharging: false)
        settings.adoptMobileDevices([phone])
        XCTAssertTrue(settings.ringRows.flatMap { $0 }.contains { $0.mobileID == "phone" })
        let drawn = settings.displayedRingRows(seen: [], mobile: [])
        XCTAssertFalse(drawn.flatMap { $0 }.contains { $0.mobileID == "phone" })
        defaults.removePersistentDomain(forName: suite)
    }

    func testPhoneDisplayNameStaysWhenTheDeviceNameChanges() {
        let suite = "MacPower.PhoneDisplayName.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        let settings = AppSettings(defaults: defaults)
        let phone = MobileBatteryDevice(id: "phone", kind: .phone, name: "王邵言’s iPhone 15 Pro", percent: 80, isCharging: false)
        settings.adoptMobileDevices([phone])
        settings.setMobileDisplayName(id: "phone", name: "  主力机  ")
        XCTAssertEqual(settings.mobileRings[0].displayName, "主力机")
        var renamed = phone
        renamed.name = "王邵言’s iPhone"
        settings.adoptMobileDevices([renamed])
        XCTAssertEqual(settings.mobileRings[0].name, "王邵言’s iPhone")
        XCTAssertEqual(settings.mobileRings[0].displayName, "主力机")
        settings.setMobileDisplayName(id: "phone", name: " ")
        XCTAssertEqual(settings.mobileRings[0].displayName, "王邵言’s iPhone")
        let again = AppSettings(defaults: defaults)
        XCTAssertNil(again.mobileRings[0].customName)
        defaults.removePersistentDomain(forName: suite)
    }

    func testBluetoothDisplayNameFallsBackAndSurvivesARenameFromTheDevice() {
        let suite = "MacPower.BluetoothDisplayName.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        let settings = AppSettings(defaults: defaults)
        let seen = BluetoothSeenDevice(address: "aa:bb", name: "AirPods Pro", connected: true, levels: [.single: 80])
        settings.addBluetoothDevice(seen)
        let address = settings.bluetoothRingDevices[0].address
        XCTAssertEqual(settings.bluetoothRingDevices[0].displayName, "AirPods Pro")
        settings.setBluetoothDisplayName(address: address, name: "  通勤耳机  ")
        XCTAssertEqual(settings.bluetoothRingDevices[0].displayName, "通勤耳机")
        settings.refreshBluetoothNames(from: [
            BluetoothSeenDevice(address: address, name: "AirPods Pro 2", connected: true, levels: [.single: 70])
        ])
        XCTAssertEqual(settings.bluetoothRingDevices[0].name, "AirPods Pro 2")
        XCTAssertEqual(settings.bluetoothRingDevices[0].displayName, "通勤耳机")
        settings.setBluetoothDisplayName(address: address, name: "   ")
        XCTAssertEqual(settings.bluetoothRingDevices[0].displayName, "AirPods Pro 2")
        let again = AppSettings(defaults: defaults)
        XCTAssertEqual(again.bluetoothRingDevices[0].displayName, "AirPods Pro 2")
        defaults.removePersistentDomain(forName: suite)
    }

    func testPhoneStaysAcrossBriefDropoutsAndClearsAfterGrace() {
        let phone = MobileBatteryDevice(id: "p", kind: .phone, name: "iPhone", percent: 80, isCharging: true)
        var seenAt: [String: Date] = [:]
        let now = Date()
        let first = MobileBatteryHold.apply(latest: [phone], previous: [], seenAt: &seenAt, now: now)
        XCTAssertEqual(first.map(\.id), ["p"])
        let held = MobileBatteryHold.apply(
            latest: [],
            previous: first,
            seenAt: &seenAt,
            now: now.addingTimeInterval(MobileBatteryHold.grace - 10)
        )
        XCTAssertEqual(held.map(\.id), ["p"])
        let gone = MobileBatteryHold.apply(
            latest: [],
            previous: held,
            seenAt: &seenAt,
            now: now.addingTimeInterval(MobileBatteryHold.grace + 10)
        )
        XCTAssertTrue(gone.isEmpty)
    }

    func testMobileBatteryScheduleSlowsToFifteenMinutesWhenClosed() {
        XCTAssertEqual(
            MobileBatterySchedule.interval(popoverOpen: true, settingsOpen: false),
            MobileBatterySchedule.activeInterval
        )
        XCTAssertEqual(
            MobileBatterySchedule.interval(popoverOpen: false, settingsOpen: true),
            MobileBatterySchedule.activeInterval
        )
        XCTAssertEqual(
            MobileBatterySchedule.interval(popoverOpen: false, settingsOpen: false),
            15 * 60
        )
        XCTAssertEqual(MobileBatteryHold.grace, 20 * 60)
    }

    func testNamesRefreshHourlyAndModelsAreReadOnce() {
        let now = Date()
        XCTAssertTrue(MobileBatteryIdentity.readNames(lastRead: nil, now: now))
        XCTAssertFalse(MobileBatteryIdentity.readNames(lastRead: now.addingTimeInterval(-3599), now: now))
        XCTAssertTrue(MobileBatteryIdentity.readNames(lastRead: now.addingTimeInterval(-3600), now: now))
        XCTAssertTrue(MobileBatteryIdentity.readModels(alreadyRead: false))
        XCTAssertFalse(MobileBatteryIdentity.readModels(alreadyRead: true))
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

    func testCaptionLayoutDefaultsToTwoLinesAndKeepsAOneLineChoice() {
        let suite = "MacPower.CaptionLayout.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        let settings = AppSettings(defaults: defaults)
        let key = AppSettings.captionLayoutKey(slot: .battery)
        XCTAssertEqual(settings.captionLayout(key: key), .stacked)
        settings.setCaptionLayout(.inline, key: key)
        XCTAssertEqual(settings.captionLayout(key: key), .inline)
        let again = AppSettings(defaults: defaults)
        XCTAssertEqual(again.captionLayout(key: key), .inline)
        again.setCaptionLayout(.stacked, key: key)
        XCTAssertEqual(AppSettings(defaults: defaults).captionLayout(key: key), .stacked)
        defaults.removePersistentDomain(forName: suite)
    }

    func testCaptionTextUsesOneLineOrNameThenValue() {
        let stacked = RingCaptionPresentation.make(
            layout: .stacked,
            name: "电量",
            value: "100%",
            inline: "电量：100%"
        )
        XCTAssertEqual(stacked.title, "电量")
        XCTAssertEqual(stacked.caption, "100%")

        let inline = RingCaptionPresentation.make(
            layout: .inline,
            name: "电量",
            value: "100%",
            inline: "电量：100%"
        )
        XCTAssertNil(inline.title)
        XCTAssertEqual(inline.caption, "电量：100%")

        let unnamed = RingCaptionPresentation.make(
            layout: .stacked,
            name: "  ",
            value: "12",
            inline: "：12"
        )
        XCTAssertNil(unnamed.title)
        XCTAssertEqual(unnamed.caption, "12")

        XCTAssertEqual(
            Localization.string("settings.rings.captionLayout.inline", language: .simplifiedChinese),
            "一行：条目：数字"
        )
        XCTAssertEqual(
            Localization.string("settings.rings.captionLayout.stacked", language: .simplifiedChinese),
            "两行：第一行条目，第二行数字"
        )
        XCTAssertEqual(
            Localization.string("ring.caption.inline %@ %@", language: .simplifiedChinese, "电量", "100%"),
            "电量：100%"
        )
    }
}
