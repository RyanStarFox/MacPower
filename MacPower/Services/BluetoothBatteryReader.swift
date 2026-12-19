import AppKit
import CoreBluetooth
import Foundation
import IOBluetooth
import IOKit.ps

enum BluetoothBatterySchedule {
    static let activeInterval: TimeInterval = 2
    static let backgroundInterval: TimeInterval = 15 * 60

    /// Fast while the panel, settings, or device picker is open. Closed, ask every 15 minutes.
    static func interval(popoverOpen: Bool, settingsOpen: Bool, pickerOpen: Bool) -> TimeInterval {
        if popoverOpen || settingsOpen || pickerOpen { return activeInterval }
        return backgroundInterval
    }
}

struct BluetoothLevelMemory: Equatable, Sendable {
    var levels: [BluetoothBatteryPart: Int]
    var charging: Set<BluetoothBatteryPart>
    var at: Date
    /// Whether the accessory was on a live link when this reading was taken.
    var connected: Bool = false
}

enum BluetoothLevelHold {
    /// Nearby accessories sometimes omit a battery for one sample. Keep the last
    /// reading briefly, but drop it the moment a live link goes away.
    static let grace: TimeInterval = 60

    static func apply(
        _ memory: inout [String: BluetoothLevelMemory],
        to devices: [BluetoothSeenDevice],
        now: Date
    ) -> [BluetoothSeenDevice] {
        let listed = Set(devices.map(\.address))
        memory = memory.filter { listed.contains($0.key) || now.timeIntervalSince($0.value.at) < grace }
        return devices.map { device in
            var copy = device
            if !copy.levels.isEmpty {
                memory[copy.address] = BluetoothLevelMemory(
                    levels: copy.levels,
                    charging: copy.charging,
                    at: now,
                    connected: copy.connected
                )
                return copy
            }
            guard let kept = memory[copy.address] else { return copy }
            // The headset was on a link and is now reported as disconnected:
            // it left, so its last percent must not stay on the ring.
            if kept.connected, !device.connected {
                memory.removeValue(forKey: copy.address)
                return copy
            }
            guard now.timeIntervalSince(kept.at) < grace else {
                memory.removeValue(forKey: copy.address)
                return copy
            }
            copy.levels = kept.levels
            if copy.charging.isEmpty { copy.charging = kept.charging }
            return copy
        }
    }
}

enum BluetoothBatteryReader {
    /// Fires on the main actor after the user grants Bluetooth access.
    @MainActor
    static var onAccessGranted: (() -> Void)?

    /// Menu-bar apps do not get a Bluetooth prompt from reading `CBManager.authorization`.
    /// Creating a central manager while the panel is open asks for access, which HFP
    /// headsets need before `batteryPercentSingle` returns a value.
    @MainActor
    static func prepareAccess() {
        guard CBManager.authorization == .notDetermined else { return }
        BluetoothPermissionPrompt.shared.prepare()
    }

    static func load() async -> [BluetoothSeenDevice] {
        async let profiler = profilerDevices()
        let live = await MainActor.run { liveDevices() }
        var merged = merge(profiler: await profiler, live: live)
        merged = applyingAccessoryPowerSources(merged)
        let charging = await MainActor.run { accessoryCharging() }
        merged = applyingAccessoryCharging(merged, chargingByAddress: charging)
        return merged
    }

    /// Headset battery from `IOBluetoothDevice`. Momentum 4 and similar HFP
    /// headsets put the percent here, not in `system_profiler`. This does not
    /// wait for the profiler process or the accessory-manager scan.
    @MainActor
    static func liveDevices() -> [BluetoothSeenDevice] {
        guard bluetoothReadsAllowed else { return [] }
        return ioBluetoothDevices()
    }

    static func profilerDevices() async -> [BluetoothSeenDevice] {
        let data = await Task.detached(priority: .utility) {
            profilerJSON()
        }.value
        return parse(data)
    }

    @MainActor
    static func accessoryCharging() -> [String: Set<BluetoothBatteryPart>] {
        BluetoothAccessoryChargingReader.prepareSession()
        return BluetoothAccessoryChargingReader.chargingByAddress()
    }

    /// `system_profiler` still supplies product / vendor / minor type. Many
    /// headsets (Sennheiser Momentum, and similar HFP gear) only expose a
    /// percent through `IOBluetoothDevice`, which is what the Bluetooth menu shows.
    private static func profilerJSON() -> Data {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
        process.arguments = ["SPBluetoothDataType", "-json"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            return Data()
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { return Data() }
        return data
    }

    /// Fills `charging` flags from the accessory-manager XPC reply. Profiler text
    /// often omits “(Charging)” for nearby AirPods, but the system menu still shows bolts.
    static func applyingAccessoryCharging(
        _ devices: [BluetoothSeenDevice],
        chargingByAddress: [String: Set<BluetoothBatteryPart>]
    ) -> [BluetoothSeenDevice] {
        guard !chargingByAddress.isEmpty else { return devices }
        return devices.map { device in
            guard let parts = chargingByAddress[device.address], !parts.isEmpty else { return device }
            var copy = device
            copy.charging.formUnion(parts)
            return copy
        }
    }

    /// Prefer profiler fields when both sources report the same part; fill
    /// missing percents from `IOBluetoothDevice`.
    static func merge(profiler: [BluetoothSeenDevice], live: [BluetoothSeenDevice]) -> [BluetoothSeenDevice] {
        var map: [String: BluetoothSeenDevice] = [:]
        for device in profiler {
            var copy = device
            copy.address = normalizeAddress(device.address)
            map[copy.address] = copy
        }
        for device in live {
            let key = normalizeAddress(device.address)
            if var existing = map[key] {
                // `system_profiler` is the connected list. IOBluetooth can report a
                // headset as disconnected after a link callback even while it is
                // still connected and still has a battery percent.
                if device.connected { existing.connected = true }
                if existing.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    existing.name = device.name
                }
                if existing.minorType == nil { existing.minorType = device.minorType }
                if existing.productID == nil { existing.productID = device.productID }
                if existing.vendorID == nil { existing.vendorID = device.vendorID }
                // A disconnected IOBluetooth device keeps its last percent forever.
                // system_profiler drops that reading once the accessory is no longer
                // nearby, which is what the Bluetooth menu does.
                if device.connected || existing.connected {
                    for (part, level) in device.levels where existing.levels[part] == nil {
                        existing.levels[part] = level
                    }
                    existing.charging.formUnion(device.charging)
                }
                // A closed case is not "connected", but IOBluetooth still reports which
                // bud or the case is on a charger. Keep those flags.
                if !device.charging.isEmpty {
                    existing.charging.formUnion(device.charging)
                }
                map[key] = existing
            } else {
                var copy = device
                copy.address = key
                if !copy.connected {
                    copy.levels = [:]
                    copy.charging = []
                }
                map[key] = copy
            }
        }
        var seen = Set<String>()
        return map.values
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            .filter { seen.insert($0.address).inserted }
    }

    @MainActor
    private final class BluetoothPermissionPrompt: NSObject, CBCentralManagerDelegate {
        static let shared = BluetoothPermissionPrompt()
        private var manager: CBCentralManager?

        func prepare() {
            guard manager == nil else { return }
            manager = CBCentralManager(
                delegate: self,
                queue: .main,
                options: [CBCentralManagerOptionShowPowerAlertKey: false]
            )
        }

        nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
            Task { @MainActor in
                guard CBManager.authorization == .allowedAlways else { return }
                BluetoothBatteryReader.onAccessGranted?()
            }
        }
    }

    private static var bluetoothReadsAllowed: Bool {
        switch CBManager.authorization {
        case .allowedAlways, .notDetermined: return true
        case .denied, .restricted: return false
        @unknown default: return false
        }
    }

    private static func ioBluetoothDevices() -> [BluetoothSeenDevice] {
        guard let paired = IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] else { return [] }
        return paired.compactMap { device in
            let address = normalizeAddress(device.addressString ?? "")
            guard !address.isEmpty else { return nil }
            let name = device.name?.trimmingCharacters(in: .whitespacesAndNewlines)
            let reading = levels(from: device)
            return BluetoothSeenDevice(
                address: address,
                name: (name?.isEmpty == false) ? name! : address,
                connected: device.isConnected(),
                levels: reading.levels,
                charging: reading.charging,
                productID: nil,
                minorType: minorType(from: device),
                vendorID: nil
            )
        }
    }

    private static func levels(from device: IOBluetoothDevice) -> (levels: [BluetoothBatteryPart: Int], charging: Set<BluetoothBatteryPart>) {
        var levels: [BluetoothBatteryPart: Int] = [:]
        var charging = Set<BluetoothBatteryPart>()
        func take(_ part: BluetoothBatteryPart, percentSelector: String, chargeSelectors: [String]) {
            if let percent = percent(device, selector: percentSelector) {
                levels[part] = percent
            }
            guard levels[part] != nil else { return }
            if chargeSelectors.contains(where: { boolFlag(device, selector: $0) }) {
                charging.insert(part)
            }
        }
        take(.single, percentSelector: "batteryPercentSingle", chargeSelectors: ["batteryChargingSingle", "isBatteryChargingSingle"])
        take(.left, percentSelector: "batteryPercentLeft", chargeSelectors: ["batteryChargingLeft", "isBatteryChargingLeft"])
        take(.right, percentSelector: "batteryPercentRight", chargeSelectors: ["batteryChargingRight", "isBatteryChargingRight"])
        take(.box, percentSelector: "batteryPercentCase", chargeSelectors: ["batteryChargingCase", "isBatteryChargingCase"])
        if levels[.single] == nil, levels.isEmpty == false {
            charging.remove(.single)
        }
        return (levels, charging)
    }

    /// Undocumented BOOL getters. Missing selectors stay false.
    private static func boolFlag(_ device: IOBluetoothDevice, selector: String) -> Bool {
        let sel = NSSelectorFromString(selector)
        guard device.responds(to: sel), let method = device.method(for: sel) else { return false }
        typealias Getter = @convention(c) (AnyObject, Selector) -> Bool
        return unsafeBitCast(method, to: Getter.self)(device, sel)
    }

    /// Undocumented getters used by the system Bluetooth menu.
    /// `0` means that part is not reported, not a measured empty pack.
    private static func percent(_ device: IOBluetoothDevice, selector: String) -> Int? {
        let sel = NSSelectorFromString(selector)
        guard device.responds(to: sel), let method = device.method(for: sel) else { return nil }
        typealias Getter = @convention(c) (AnyObject, Selector) -> UInt8
        let value = unsafeBitCast(method, to: Getter.self)(device, sel)
        guard value > 0 else { return nil }
        return min(100, Int(value))
    }

    private static func minorType(from device: IOBluetoothDevice) -> String? {
        let major = device.deviceClassMajor
        let minor = device.deviceClassMinor
        switch (major, minor) {
        case (4, 1): return "Headset"
        case (4, 2): return "Hands-free"
        case (4, 6): return "Headphones"
        case (4, 5): return "Speaker"
        case (4, 8): return "Car Audio"
        case (5, 16): return "Keyboard"
        case (5, 32): return "Mouse"
        case (5, 37): return "Magic Trackpad"
        default: return nil
        }
    }

    static func normalizeAddress(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .uppercased()
            .replacingOccurrences(of: "-", with: ":")
    }

    static func parse(_ data: Data) -> [BluetoothSeenDevice] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let groups = root["SPBluetoothDataType"] as? [[String: Any]],
              let group = groups.first
        else { return [] }
        var devices: [BluetoothSeenDevice] = []
        devices.append(contentsOf: readDevices(in: group["device_connected"], connected: true))
        devices.append(contentsOf: readDevices(in: group["device_not_connected"], connected: false))
        var seen = Set<String>()
        return devices.filter { seen.insert($0.address).inserted }
    }

    private static func readDevices(in value: Any?, connected: Bool) -> [BluetoothSeenDevice] {
        guard let entries = value as? [[String: Any]] else { return [] }
        return entries.compactMap { entry in
            guard let (name, info) = entry.first, let info = info as? [String: Any] else { return nil }
            let address = normalizeAddress((info["device_address"] as? String) ?? "")
            guard !address.isEmpty else { return nil }
            let reading = levels(in: info)
            return BluetoothSeenDevice(
                address: address,
                name: name,
                connected: connected,
                levels: reading.levels,
                charging: reading.charging,
                productID: text(info["device_productID"]),
                minorType: text(info["device_minorType"]),
                vendorID: text(info["device_vendorID"])
            )
        }
    }

    private static func levels(in info: [String: Any]) -> (levels: [BluetoothBatteryPart: Int], charging: Set<BluetoothBatteryPart>) {
        var levels: [BluetoothBatteryPart: Int] = [:]
        var charging = Set<BluetoothBatteryPart>()
        func store(_ part: BluetoothBatteryPart, _ key: String) {
            guard let parsed = percent(info[key]) else { return }
            levels[part] = parsed.percent
            if parsed.charging { charging.insert(part) }
        }
        store(.single, "device_batteryLevel")
        store(.left, "device_batteryLevelLeft")
        store(.right, "device_batteryLevelRight")
        store(.box, "device_batteryLevelCase")
        if levels[.single] == nil, levels.isEmpty == false {
            levels[.single] = nil
            charging.remove(.single)
        }
        return (levels, charging)
    }

    private static func text(_ value: Any?) -> String? {
        if let raw = value as? String {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
        if let number = value as? Int { return String(number) }
        if let number = value as? Double { return String(Int(number)) }
        return nil
    }

    private static func percent(_ value: Any?) -> (percent: Int, charging: Bool)? {
        if let number = value as? Int { return (min(100, max(0, number)), false) }
        if let number = value as? Double { return (min(100, max(0, Int(number.rounded()))), false) }
        guard let raw = value as? String else { return nil }
        let tail = raw.drop { !$0.isNumber && $0 != "-" }
        let digits = tail.prefix { $0.isNumber || $0 == "-" }
        guard let number = Int(digits) else { return nil }
        return (min(100, max(0, number)), textSaysCharging(raw))
    }

    /// `system_profiler` appends " (Charging)" while that part is on a charger.
    private static func textSaysCharging(_ text: String) -> Bool {
        let lower = text.lowercased()
        if lower.contains("not charging") || text.contains("未充电") || text.contains("未充電") {
            return false
        }
        return lower.contains("charging") || text.contains("充电") || text.contains("充電")
    }

    /// The system battery widget and `pmset -g accps` read accessory percents and
    /// charging state from `powerd`. Long-lived processes can see stale or zero
    /// values from `IOBluetoothDevice` after a headset reconnects; filling from
    /// accessory power sources keeps HFP headsets like MOMENTUM 4 steady.
    static func applyingAccessoryPowerSources(_ devices: [BluetoothSeenDevice]) -> [BluetoothSeenDevice] {
        applyingPowerSources(devices, sources: accessoryPowerSources())
    }

    static func applyingPowerSources(
        _ devices: [BluetoothSeenDevice],
        sources: [NSDictionary]
    ) -> [BluetoothSeenDevice] {
        let parts = flattenedPowerSources(sources).filter(\.isPresent)
        guard !parts.isEmpty else { return devices }
        return devices.map { device in
            var copy = device
            for source in parts {
                guard let part = source.part, powerSource(source, matches: device) else { continue }
                if let level = source.level {
                    copy.levels[part] = level
                }
                if source.onPower {
                    copy.charging.insert(part)
                }
            }
            return copy
        }
    }

    /// The system battery menu reads case charging from accessory power sources.
    /// `system_profiler` often omits “(Charging)” on the case, and this macOS build
    /// has no charging flag on `IOBluetoothDevice`.
    static func powerSourceCharging(matching devices: [BluetoothSeenDevice]) -> [String: Set<BluetoothBatteryPart>] {
        chargingByAddress(matching: devices, sources: accessoryPowerSources())
    }

    static func chargingByAddress(
        matching devices: [BluetoothSeenDevice],
        sources: [NSDictionary]
    ) -> [String: Set<BluetoothBatteryPart>] {
        var result: [String: Set<BluetoothBatteryPart>] = [:]
        for source in flattenedPowerSources(sources) {
            guard source.isPresent, let part = source.part, source.onPower else { continue }
            for device in devices where powerSource(source, matches: device) {
                result[device.address, default: []].insert(part)
            }
        }
        return result
    }

    private static func accessoryPowerSources() -> [NSDictionary] {
        guard let raw = IOPSCopyPowerSourcesByType(4)?.takeRetainedValue() else { return [] }
        return raw as? [NSDictionary] ?? []
    }
}

@_silgen_name("IOPSCopyPowerSourcesByType")
private func IOPSCopyPowerSourcesByType(_ type: Int32) -> Unmanaged<CFArray>?

private struct AccessoryPowerPart {
    var part: BluetoothBatteryPart?
    var level: Int?
    var isPresent: Bool
    var onPower: Bool
    var productID: Int?
    var names: [String]
}

private func flattenedPowerSources(_ sources: [NSDictionary]) -> [AccessoryPowerPart] {
    var parts: [AccessoryPowerPart] = []
    func visit(_ source: NSDictionary) {
        let nested = source["Combined Parts"] as? [NSDictionary] ?? []
        let identifier = source["Part Identifier"] as? String
        if identifier != "Combined" || nested.isEmpty {
            let present = powerSourceIsPresent(source)
            parts.append(AccessoryPowerPart(
                part: powerPart(identifier),
                level: present ? powerSourceLevel(source) : nil,
                isPresent: present,
                onPower: powerSourceIsOnPower(source),
                productID: powerProductID(source["Product ID"]),
                names: [source["Name"] as? String, source["Part Name"] as? String].compactMap { $0 }
            ))
        }
        nested.forEach(visit)
    }
    sources.forEach(visit)
    return parts
}

private func powerSourceIsPresent(_ source: NSDictionary) -> Bool {
    guard let flag = source["Is Present"] as? NSNumber else { return true }
    return flag.boolValue
}

private func powerSourceLevel(_ source: NSDictionary) -> Int? {
    guard let current = (source["Current Capacity"] as? NSNumber)?.intValue, current >= 0 else { return nil }
    if let maximum = (source["Max Capacity"] as? NSNumber)?.intValue, maximum > 0, maximum != 100 {
        let scaled = Int((Double(current) / Double(maximum) * 100).rounded())
        return min(100, max(0, scaled))
    }
    return min(100, max(0, current))
}

private func powerPart(_ identifier: String?) -> BluetoothBatteryPart? {
    switch identifier {
    case "Case": .box
    case "Left": .left
    case "Right": .right
    case "Single": .single
    default: nil
    }
}

private func powerSourceIsOnPower(_ source: NSDictionary) -> Bool {
    if let charging = source["Is Charging"] as? NSNumber, charging.boolValue { return true }
    return (source["Power Source State"] as? String) == "AC Power"
}

private func powerProductID(_ value: Any?) -> Int? {
    if let number = value as? NSNumber {
        let int = number.intValue
        return int > 0 ? int : nil
    }
    if let text = value as? String { return powerProductID(text) }
    return nil
}

private func powerProductID(_ text: String) -> Int? {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    if trimmed.lowercased().hasPrefix("0x"), let value = Int(trimmed.dropFirst(2), radix: 16), value > 0 {
        return value
    }
    if let value = Int(trimmed), value > 0 { return value }
    return nil
}

private func powerSource(_ source: AccessoryPowerPart, matches device: BluetoothSeenDevice) -> Bool {
    let deviceProduct = device.productID.flatMap(powerProductID)
    if let deviceProduct, let sourceProduct = source.productID, deviceProduct != sourceProduct {
        return false
    }
    let deviceName = powerNameKey(device.name)
    guard !deviceName.isEmpty else { return false }
    return source.names.contains { powerNameMatches(device: deviceName, source: powerNameKey($0)) }
}

private func powerNameKey(_ name: String) -> String {
    name.trimmingCharacters(in: .whitespacesAndNewlines)
        .replacingOccurrences(of: "’", with: "'")
        .replacingOccurrences(of: "‘", with: "'")
}

private func powerNameMatches(device: String, source: String) -> Bool {
    if device == source { return true }
    guard source.hasPrefix(device) else { return false }
    guard let next = source.dropFirst(device.count).unicodeScalars.first else { return false }
    let asciiWord = next.value <= 127
        && (CharacterSet.alphanumerics.contains(next) || CharacterSet.whitespaces.contains(next))
    return !asciiWord
}

// MARK: - Accessory charging (MobileBluetooth)

enum BluetoothAccessoryChargingReader {
    static let statusByteCount = 40

    /// Parses `BTAccessoryManagerGetDeviceBatteryStatus`’s out-buffer.
    static func parseStatusBuffer(_ bytes: [UInt8]) -> (levels: [BluetoothBatteryPart: Int], charging: Set<BluetoothBatteryPart>) {
        guard bytes.count >= statusByteCount else { return ([:], []) }
        func level(_ offset: Int) -> Int? {
            let value = Int(bytes[offset])
            guard value > 0 else { return nil }
            return min(100, value)
        }
        func isCharging(_ offset: Int) -> Bool {
            let raw = bytes.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: offset, as: Int32.self) }
            return raw != 0
        }
        var levels: [BluetoothBatteryPart: Int] = [:]
        var charging = Set<BluetoothBatteryPart>()
        if let value = level(0x00) { levels[.single] = value }
        if isCharging(0x04) { charging.insert(.single) }
        if let value = level(0x08) { levels[.right] = value }
        if isCharging(0x0c) { charging.insert(.right) }
        if let value = level(0x10) { levels[.left] = value }
        if isCharging(0x14) { charging.insert(.left) }
        if let value = level(0x18) { levels[.box] = value }
        if isCharging(0x1c) { charging.insert(.box) }
        if levels[.single] == nil, levels.isEmpty == false {
            charging.remove(.single)
        }
        return (levels, charging)
    }

    @MainActor
    private static var cachedCharging: [String: Set<BluetoothBatteryPart>] = [:]

    /// Warms the MobileBluetooth session without blocking a long poll on every menu refresh.
    @MainActor
    static func prepareSession() {
        MobileBluetoothAPI.beginAttach()
        _ = MobileBluetoothAPI.accessoryManagerID(waitUntil: MobileBluetoothAPI.hasSession ? 0.05 : 0.35)
    }

    @MainActor
    static func chargingByAddress() -> [String: Set<BluetoothBatteryPart>] {
        guard MobileBluetoothAPI.isAvailable, let paired = IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] else {
            return cachedCharging
        }
        MobileBluetoothAPI.beginAttach()
        let wait = MobileBluetoothAPI.hasSession ? 0.1 : 0.35
        guard let managerID = MobileBluetoothAPI.accessoryManagerID(waitUntil: wait), managerID != 0 else {
            return cachedCharging
        }
        var map: [String: Set<BluetoothBatteryPart>] = [:]
        for device in paired {
            let address = BluetoothBatteryReader.normalizeAddress(device.addressString ?? "")
            guard !address.isEmpty else { continue }
            guard let bytes = MobileBluetoothAPI.batteryStatus(managerID: managerID, device: device) else { continue }
            let parsed = parseStatusBuffer(bytes)
            guard !parsed.charging.isEmpty else { continue }
            map[address] = parsed.charging
        }
        if !map.isEmpty {
            cachedCharging = map
        }
        return map.isEmpty ? cachedCharging : map
    }
}

private let bluetoothSessionEvent: @convention(c) (
    UnsafeMutableRawPointer?, UInt32, UnsafeMutableRawPointer?, UnsafeMutableRawPointer?
) -> Void = { _, _, _, _ in }

@MainActor
private enum MobileBluetoothAPI {
    typealias SessionCallback = @convention(c) (UnsafeMutableRawPointer?, UInt32, UnsafeMutableRawPointer?, UnsafeMutableRawPointer?) -> Void
    typealias AttachFn = @convention(c) (UnsafePointer<CChar>?, OpaquePointer?, SessionCallback?, UnsafeMutableRawPointer?) -> Int32
    typealias FirstSessionFn = @convention(c) () -> UInt64
    typealias GetDefaultFn = @convention(c) (UInt64, UnsafeMutablePointer<UInt64>?) -> Int32
    typealias BatStatusFn = @convention(c) (UInt64, UnsafeMutableRawPointer, UnsafeMutableRawPointer) -> Int32

    private static let frameworkPath =
        "/System/Library/PrivateFrameworks/MobileBluetooth.framework/MobileBluetooth"

    private static var handle: UnsafeMutableRawPointer?
    private static var clientName: UnsafeMutablePointer<CChar>?
    private static var attachStarted = false
    private static var cachedSession: UInt64?
    private static var cachedManagerID: UInt64?

    static var hasSession: Bool { (cachedSession ?? 0) != 0 }

    static func beginAttach() {
        guard isAvailable, !attachStarted else { return }
        attachStarted = true
        let bundleID = Bundle.main.bundleIdentifier ?? "app.macpower.MacPower"
        clientName = strdup(bundleID)
        guard let queue = mainDispatchQueue else { return }
        _ = attach(clientName, queue, bluetoothSessionEvent, nil)
    }

    /// `dispatch_get_main_queue()` is `&_dispatch_main_q`. The Swift object pointer is not a queue.
    private static var mainDispatchQueue: OpaquePointer? {
        guard let symbol = dlsym(dlopen("/usr/lib/system/libdispatch.dylib", RTLD_LAZY), "_dispatch_main_q") else {
            return nil
        }
        return OpaquePointer(symbol)
    }

    static var isAvailable: Bool {
        if handle != nil { return true }
        handle = dlopen(frameworkPath, RTLD_LAZY)
        return handle != nil
            && dlsym(handle, "BTSessionAttachWithQueue") != nil
            && dlsym(handle, "BTAccessoryManagerGetDefault") != nil
            && dlsym(handle, "BTAccessoryManagerGetDeviceBatteryStatus") != nil
    }

    static func accessoryManagerID(waitUntil timeout: TimeInterval) -> UInt64? {
        guard isAvailable else { return nil }
        if let cachedManagerID, cachedManagerID != 0 { return cachedManagerID }
        guard let session = sessionHandle(waitUntil: timeout), session != 0 else { return nil }
        var managerID: UInt64 = 0
        let code = getDefault(session, &managerID)
        guard code == 0, managerID != 0 else { return nil }
        cachedManagerID = managerID
        return managerID
    }

    static func batteryStatus(managerID: UInt64, device: IOBluetoothDevice) -> [UInt8]? {
        guard isAvailable else { return nil }
        var buffer = [UInt8](repeating: 0, count: BluetoothAccessoryChargingReader.statusByteCount)
        let code = buffer.withUnsafeMutableBytes { raw in
            batStatus(managerID, Unmanaged.passUnretained(device).toOpaque(), raw.baseAddress!)
        }
        guard code == 0 else { return nil }
        return buffer
    }

    private static func sessionHandle(waitUntil timeout: TimeInterval) -> UInt64? {
        if let cachedSession, cachedSession != 0 { return cachedSession }
        beginAttach()
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            let session = firstSessionHandle()
            if session != 0 {
                cachedSession = session
                return session
            }
            RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.05))
        }
        let session = firstSessionHandle()
        if session != 0 { cachedSession = session }
        return session == 0 ? nil : session
    }

    private static var attach: AttachFn {
        unsafeBitCast(dlsym(handle, "BTSessionAttachWithQueue"), to: AttachFn.self)
    }

    private static var firstSessionHandle: FirstSessionFn {
        unsafeBitCast(dlsym(handle, "getFirstSessionHandle"), to: FirstSessionFn.self)
    }

    private static var getDefault: GetDefaultFn {
        unsafeBitCast(dlsym(handle, "BTAccessoryManagerGetDefault"), to: GetDefaultFn.self)
    }

    private static var batStatus: BatStatusFn {
        unsafeBitCast(dlsym(handle, "BTAccessoryManagerGetDeviceBatteryStatus"), to: BatStatusFn.self)
    }
}

enum HeadphoneSymbols {
    static func glyph(model: HeadphoneModel, part: BluetoothBatteryPart) -> GlyphSlot {
        slot(firstExisting(model.symbolCandidates(part: part)))
    }

    static func glyph(model: HeadphoneModel, parts: [BluetoothBatteryPart]) -> GlyphSlot {
        slot(firstExisting(model.symbolCandidates(parts: parts)))
    }

    static func choices(model: HeadphoneModel) -> [GlyphSlot] {
        let modelNames = Set(
            [model.symbolName(parts: [.single, .left])]
                + [BluetoothBatteryPart.left, .right, .box, .single].map { model.symbolName(part: $0) }
        )
        var seen = Set<String>()
        return model.choiceNames().compactMap { name in
            let resolved: String
            if NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil {
                resolved = name
            } else if modelNames.contains(name) {
                resolved = firstExisting([name])
            } else {
                return nil
            }
            guard seen.insert(resolved).inserted else { return nil }
            return slot(resolved)
        }
    }

    private static func slot(_ name: String) -> GlyphSlot {
        if name.hasPrefix(systemImagePrefix) {
            return GlyphSlot(source: .system, name: resolved(name), template: false, scale: 1, opticalScale: 1)
        }
        return .system(resolved(name))
    }

    static let systemImagePrefix = "system-bluetooth:"

    static func systemImageToken(_ file: String) -> String {
        systemImagePrefix + file
    }

    static func systemImage(named file: String) -> NSImage? {
        guard !file.isEmpty, !file.contains("/"), !file.contains("..") else { return nil }
        let url = URL(fileURLWithPath: "/System/Library/PrivateFrameworks/CoreBluetoothUI.framework/Resources", isDirectory: true)
            .appendingPathComponent(file)
        return NSImage(contentsOf: url)
    }

    /// First candidate that exists on this Mac. A missing specific drawing falls back to a generic radio symbol, then headphones.
    private static func firstExisting(_ names: [String]) -> String {
        for name in names {
            if name.hasPrefix(systemImagePrefix) {
                let file = String(name.dropFirst(systemImagePrefix.count))
                if systemImage(named: file) != nil { return name }
                continue
            }
            if NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil { return name }
        }
        if NSImage(systemSymbolName: "dot.radiowaves.left.and.right", accessibilityDescription: nil) != nil {
            return "dot.radiowaves.left.and.right"
        }
        return "headphones"
    }

    /// System SF Symbols, or a Bluetooth product image shipped with macOS. A missing name falls back to the generic headphones symbol.
    private static func resolved(_ name: String) -> String {
        if name.hasPrefix(systemImagePrefix) {
            let file = String(name.dropFirst(systemImagePrefix.count))
            if systemImage(named: file) != nil { return name }
            return resolved("airpods.gen4")
        }
        if NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil { return name }
        if name != "headphones", NSImage(systemSymbolName: "headphones", accessibilityDescription: nil) != nil {
            return "headphones"
        }
        return name
    }
}
