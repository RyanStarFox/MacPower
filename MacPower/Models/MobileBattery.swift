import Foundation

enum MobileBatteryKind: String, Codable, Equatable, Sendable {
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

struct MobileRingRecord: Codable, Equatable, Identifiable, Sendable {
    var id: String
    var name: String
    var kind: MobileBatteryKind
    var colorID: UUID?
    var hidden: Bool
    /// Shown on the ring when set. Empty keeps the name reported by the device.
    var customName: String? = nil

    var displayName: String {
        let chosen = customName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !chosen.isEmpty { return chosen }
        let reported = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return reported.isEmpty ? kind.fallbackName : reported
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, kind, colorID, hidden, customName
    }

    init(id: String, name: String, kind: MobileBatteryKind, colorID: UUID?, hidden: Bool, customName: String? = nil) {
        self.id = id
        self.name = name
        self.kind = kind
        self.colorID = colorID
        self.hidden = hidden
        self.customName = customName
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        kind = try container.decode(MobileBatteryKind.self, forKey: .kind)
        colorID = try container.decodeIfPresent(UUID.self, forKey: .colorID)
        hidden = try container.decode(Bool.self, forKey: .hidden)
        customName = try container.decodeIfPresent(String.self, forKey: .customName)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        try container.encode(kind, forKey: .kind)
        try container.encodeIfPresent(colorID, forKey: .colorID)
        try container.encode(hidden, forKey: .hidden)
        try container.encodeIfPresent(customName, forKey: .customName)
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

enum MobileBatterySchedule {
    static let activeInterval: TimeInterval = 15
    static let backgroundInterval: TimeInterval = 15 * 60

    /// Fast while the panel or settings is open. Closed, ask every 15 minutes
    /// so the last reading is not hours old. Opening asks immediately.
    static func interval(popoverOpen: Bool, settingsOpen: Bool) -> TimeInterval {
        if popoverOpen || settingsOpen { return activeInterval }
        return backgroundInterval
    }
}

enum MobileBatteryIdentity {
    /// Names change rarely. Ask again at most once an hour.
    static let nameInterval: TimeInterval = 3600

    static func readNames(lastRead: Date?, now: Date) -> Bool {
        guard let lastRead else { return true }
        return now.timeIntervalSince(lastRead) >= nameInterval
    }

    /// The model does not change while the app is running. Read it on the first successful pass.
    static func readModels(alreadyRead: Bool) -> Bool {
        !alreadyRead
    }
}

enum MobileBatteryHold {
    /// Keep the last reading across one missed 15-minute background poll.
    static let grace: TimeInterval = 20 * 60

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
    /// A reading that is not already placed goes on the last row.
    /// Hidden ids stay out, so removing a phone in settings keeps it removed.
    static func appending(
        _ devices: [MobileBatteryDevice],
        to rows: [[RingItem]],
        except hidden: Set<String> = []
    ) -> [[RingItem]] {
        guard !devices.isEmpty else { return rows }
        var rows = rows
        if rows.isEmpty { rows = [[]] }
        var last = rows.removeLast()
        var seen = Set(rows.flatMap { $0.compactMap(\.mobileID) })
        for item in last {
            if let mobileID = item.mobileID { seen.insert(mobileID) }
        }
        for device in devices where !hidden.contains(device.id) && seen.insert(device.id).inserted {
            last.append(.mobile(device.id))
        }
        rows.append(last)
        return rows
    }
}
