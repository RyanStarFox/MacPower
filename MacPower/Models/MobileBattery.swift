import Foundation

enum MobileBatteryKind: String, Equatable, Sendable {
    case phone
    case pad
    case pod
    case vision
    case watch
    /// A trusted device published a battery percent, but it is not one of the known classes.
    case device

    var symbolName: String {
        switch self {
        case .phone: "iphone"
        case .pad: "ipad"
        case .pod: "ipod"
        case .vision: "visionpro"
        case .watch: "applewatch"
        case .device: "battery.100"
        }
    }

    var fallbackName: String {
        switch self {
        case .phone: "iPhone"
        case .pad: "iPad"
        case .pod: "iPod"
        case .vision: "Apple Vision"
        case .watch: "Apple Watch"
        case .device: "Device"
        }
    }
}

struct MobileBatteryDevice: Equatable, Identifiable, Sendable {
    var id: String
    var kind: MobileBatteryKind
    var name: String
    var percent: Int
    var isCharging: Bool
    /// On a cable or charger. The bolt appears as soon as this is true, even before the cell is drawing current.
    var externalConnected: Bool = false
    /// Battery is full while still on power. Apple often clears `BatteryIsCharging` in this state.
    var fullyCharged: Bool = false

    /// iPhone, iPad, and Apple Watch show a bolt whenever the system would, without the AirPods badge toggle.
    var showsChargeBolt: Bool {
        isCharging || externalConnected || fullyCharged
    }

    var displayName: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? kind.fallbackName : trimmed
    }

    var symbolName: String { kind.symbolName }
}

struct MobileBatterySnapshot: Equatable, Sendable {
    var devices: [MobileBatteryDevice]
    /// A listed device has no pair record for this Mac. No percentage is invented.
    var needsTrust: Bool

    static let empty = MobileBatterySnapshot(devices: [], needsTrust: false)
}

enum MobileBatteryParser {
    static func parse(_ data: Data) -> MobileBatterySnapshot {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return .empty
        }
        guard (object["schemaVersion"] as? NSNumber)?.intValue == 1 else { return .empty }
        let devices = (object["devices"] as? [Any] ?? []).compactMap(device(from:))
        let needsTrust = (object["unavailable"] as? [Any] ?? []).contains { item in
            guard let record = item as? [String: Any], let reason = record["reason"] as? String else { return false }
            return reason == "trust-required" || reason == "host-identity-missing"
        }
        return MobileBatterySnapshot(devices: devices, needsTrust: needsTrust)
    }

    private static func device(from value: Any) -> MobileBatteryDevice? {
        guard let record = value as? [String: Any],
              let id = nonEmptyString(record["id"]),
              let kind = (record["kind"] as? String).flatMap(MobileBatteryKind.init(rawValue:)),
              let percent = percent(record["percent"])
        else { return nil }
        let name = nonEmptyString(record["name"]) ?? ""
        let charging = bool(record["charging"]) == true
        let external = bool(record["external"]) == true
        let fullyCharged = bool(record["fullyCharged"]) == true
        return MobileBatteryDevice(
            id: id,
            kind: kind,
            name: name,
            percent: percent,
            isCharging: charging,
            externalConnected: external,
            fullyCharged: fullyCharged
        )
    }

    private static func nonEmptyString(_ value: Any?) -> String? {
        guard let text = value as? String else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func percent(_ value: Any?) -> Int? {
        guard let number = value as? NSNumber else { return nil }
        if CFGetTypeID(number) == CFBooleanGetTypeID() { return nil }
        let double = number.doubleValue
        guard double.isFinite, double.rounded() == double else { return nil }
        let int = number.intValue
        guard (0...100).contains(int) else { return nil }
        return int
    }

    private static func bool(_ value: Any?) -> Bool? {
        guard let number = value as? NSNumber else { return nil }
        if CFGetTypeID(number) == CFBooleanGetTypeID() { return number.boolValue }
        // Older helper builds boxed a real plist boolean as the integer 0 or 1.
        guard !CFNumberIsFloatType(number) else { return nil }
        switch number.intValue {
        case 0 where number.doubleValue == 0: return false
        case 1 where number.doubleValue == 1: return true
        default: return nil
        }
    }
}

enum MobileBatteryHold {
    /// iPhone and Apple Watch stay on the board for a minute after a reading drops out.
    static let grace: TimeInterval = 60

    static func apply(
        latest: [MobileBatteryDevice],
        previous: [MobileBatteryDevice],
        seenAt: inout [String: Date],
        now: Date
    ) -> [MobileBatteryDevice] {
        let latestByID = Dictionary(uniqueKeysWithValues: latest.map { ($0.id, $0) })
        var result: [MobileBatteryDevice] = []
        var used = Set<String>()
        for old in previous {
            if let fresh = latestByID[old.id] {
                seenAt[old.id] = now
                result.append(fresh)
                used.insert(old.id)
            } else if let at = seenAt[old.id], now.timeIntervalSince(at) < grace {
                result.append(old)
                used.insert(old.id)
            } else {
                seenAt.removeValue(forKey: old.id)
            }
        }
        for device in latest where used.insert(device.id).inserted {
            seenAt[device.id] = now
            result.append(device)
        }
        return result
    }
}

enum MobileBatteryBoard {
    /// Live readings sit on the last ring row. They are not saved into the layout,
    /// so a phone that is no longer trusted or connected disappears.
    static func appending(_ devices: [MobileBatteryDevice], to rows: [[RingItem]]) -> [[RingItem]] {
        guard !devices.isEmpty else { return rows }
        var rows = rows
        if rows.isEmpty { rows = [[]] }
        var last = rows.removeLast()
        var seen = Set(rows.flatMap { $0.compactMap(\.mobileID) })
        for item in last {
            if let mobileID = item.mobileID { seen.insert(mobileID) }
        }
        for device in devices where seen.insert(device.id).inserted {
            last.append(.mobile(device.id))
        }
        rows.append(last)
        return rows
    }
}
