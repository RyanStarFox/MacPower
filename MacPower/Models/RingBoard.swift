import Foundation

enum BluetoothBatteryPart: String, Codable, CaseIterable, Identifiable, Sendable {
    case single
    case left
    case right
    case box

    var id: String { rawValue }

    var sortIndex: Int {
        switch self {
        case .left: 0
        case .right: 1
        case .box: 2
        case .single: 3
        }
    }

    var localizationKey: String {
        switch self {
        case .single: "settings.rings.bluetooth.single"
        case .left: "settings.rings.bluetooth.left"
        case .right: "settings.rings.bluetooth.right"
        case .box: "settings.rings.bluetooth.case"
        }
    }

    var shortLocalizationKey: String {
        switch self {
        case .single: "settings.rings.bluetooth.single"
        case .left: "settings.rings.bluetooth.leftShort"
        case .right: "settings.rings.bluetooth.rightShort"
        case .box: "settings.rings.bluetooth.caseShort"
        }
    }

    static func ordered(_ parts: [BluetoothBatteryPart]) -> [BluetoothBatteryPart] {
        parts.sorted { $0.sortIndex < $1.sortIndex }
    }
}

enum BluetoothDisconnectedStyle: String, Codable, CaseIterable, Identifiable, Sendable {
    case hide
    case empty

    var id: String { rawValue }

    var localizationKey: String {
        switch self {
        case .hide: "settings.rings.bluetooth.hide"
        case .empty: "settings.rings.bluetooth.placeholder"
        }
    }
}

/// A merged ring is missing one of its levels, but the device is still connected.
enum BluetoothIncompleteStyle: String, Codable, CaseIterable, Identifiable, Sendable {
    case hide
    case showRemaining

    var id: String { rawValue }

    var localizationKey: String {
        switch self {
        case .hide: "settings.rings.bluetooth.incompleteHide"
        case .showRemaining: "settings.rings.bluetooth.incompleteRest"
        }
    }
}

/// How the charging bolt is drawn. Charging and full each pick one.
enum ChargeBoltStyle: String, Codable, CaseIterable, Identifiable, Sendable {
    case hidden
    case systemBlack
    case systemWhite
    case systemErase
    /// Light appearance uses system black. Dark appearance uses system white.
    case oppositeSystem
    case fullGreen
    case custom

    var id: String { rawValue }

    var localizationKey: String {
        switch self {
        case .hidden: "settings.rings.bolt.hidden"
        case .systemBlack: "settings.rings.bolt.black"
        case .systemWhite: "settings.rings.bolt.white"
        case .systemErase: "settings.rings.bolt.erase"
        case .oppositeSystem: "settings.rings.bolt.opposite"
        case .fullGreen: "settings.rings.bolt.green"
        case .custom: "settings.rings.bolt.custom"
        }
    }
}

/// Caption under a single-value ring. Inline keeps "电量：100%". Stacked puts the name above the number.
enum RingCaptionLayout: String, Codable, CaseIterable, Identifiable, Sendable {
    case inline
    case stacked

    var id: String { rawValue }

    var localizationKey: String {
        switch self {
        case .inline: "settings.rings.captionLayout.inline"
        case .stacked: "settings.rings.captionLayout.stacked"
        }
    }
}

struct RingCaptionPresentation: Equatable, Sendable {
    var title: String?
    var caption: String

    static func make(layout: RingCaptionLayout, name: String, value: String, inline: String) -> RingCaptionPresentation {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return RingCaptionPresentation(title: nil, caption: value)
        }
        switch layout {
        case .inline:
            return RingCaptionPresentation(title: nil, caption: inline)
        case .stacked:
            return RingCaptionPresentation(title: trimmed, caption: value)
        }
    }
}

enum ChargeBoltPolicy {
    /// Below 100% uses the charging choice. At 100% uses the full choice.
    static func style(
        percent: Int,
        charging: Bool,
        chargingStyle: ChargeBoltStyle,
        fullStyle: ChargeBoltStyle
    ) -> ChargeBoltStyle {
        guard charging else { return .hidden }
        return percent >= 100 ? fullStyle : chargingStyle
    }
}

enum RingChargeBadgeMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case systemWhite
    case ringColor

    var id: String { rawValue }

    var localizationKey: String {
        switch self {
        case .systemWhite: "settings.rings.chargeBadge.white"
        case .ringColor: "settings.rings.chargeBadge.ringColor"
        }
    }
}

struct RingChargeBadgeStyle: Codable, Equatable, Sendable {
    var enabled: Bool
    var mode: RingChargeBadgeMode
    /// 0 is the top of the ring: the stroke gradient starts there after the -90° rotation.
    var samplePercent: Int
    /// Nil follows the shared charging-bolt choice. Set per Bluetooth part.
    var chargingStyle: ChargeBoltStyle?
    /// Nil follows the shared full-bolt choice.
    var fullStyle: ChargeBoltStyle?
    var chargingCustom: ChargeBoltCustomColors?
    var fullCustom: ChargeBoltCustomColors?

    static let off = RingChargeBadgeStyle()
    static let on = RingChargeBadgeStyle(enabled: true)

    init(
        enabled: Bool = false,
        mode: RingChargeBadgeMode = .systemWhite,
        samplePercent: Int = 0,
        chargingStyle: ChargeBoltStyle? = nil,
        fullStyle: ChargeBoltStyle? = nil,
        chargingCustom: ChargeBoltCustomColors? = nil,
        fullCustom: ChargeBoltCustomColors? = nil
    ) {
        self.enabled = enabled
        self.mode = mode
        self.samplePercent = min(100, max(0, samplePercent))
        self.chargingStyle = chargingStyle
        self.fullStyle = fullStyle
        self.chargingCustom = chargingCustom
        self.fullCustom = fullCustom
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try container.decodeIfPresent(Bool.self, forKey: .enabled) ?? false
        mode = try container.decodeIfPresent(RingChargeBadgeMode.self, forKey: .mode) ?? .systemWhite
        let stored = try container.decodeIfPresent(Int.self, forKey: .samplePercent) ?? 0
        samplePercent = min(100, max(0, stored))
        chargingStyle = try container.decodeIfPresent(ChargeBoltStyle.self, forKey: .chargingStyle)
        fullStyle = try container.decodeIfPresent(ChargeBoltStyle.self, forKey: .fullStyle)
        chargingCustom = try container.decodeIfPresent(ChargeBoltCustomColors.self, forKey: .chargingCustom)
        fullCustom = try container.decodeIfPresent(ChargeBoltCustomColors.self, forKey: .fullCustom)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(enabled, forKey: .enabled)
        try container.encode(mode, forKey: .mode)
        try container.encode(samplePercent, forKey: .samplePercent)
        try container.encodeIfPresent(chargingStyle, forKey: .chargingStyle)
        try container.encodeIfPresent(fullStyle, forKey: .fullStyle)
        try container.encodeIfPresent(chargingCustom, forKey: .chargingCustom)
        try container.encodeIfPresent(fullCustom, forKey: .fullCustom)
    }

    private enum CodingKeys: String, CodingKey {
        case enabled, mode, samplePercent, chargingStyle, fullStyle, chargingCustom, fullCustom
    }
}

struct RingIconRGB: Codable, Equatable, Sendable {
    var red: Double
    var green: Double
    var blue: Double
}

/// Custom bolt ink for light and dark. A save from before the split stores one color and both appearances keep it.
struct ChargeBoltCustomColors: Codable, Equatable, Sendable {
    var light: RingIconRGB
    var dark: RingIconRGB

    init(light: RingIconRGB, dark: RingIconRGB) {
        self.light = light
        self.dark = dark
    }

    init(both: RingIconRGB) {
        light = both
        dark = both
    }

    init(from decoder: Decoder) throws {
        let probe = try decoder.container(keyedBy: CodingKeys.self)
        if probe.contains(.light) || probe.contains(.dark) {
            let decodedLight = try probe.decodeIfPresent(RingIconRGB.self, forKey: .light)
            let decodedDark = try probe.decodeIfPresent(RingIconRGB.self, forKey: .dark)
            let fallback = decodedLight ?? decodedDark ?? RingIconRGB(red: 1, green: 1, blue: 1)
            light = decodedLight ?? fallback
            dark = decodedDark ?? fallback
            return
        }
        let single = try RingIconRGB(from: decoder)
        light = single
        dark = single
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(light, forKey: .light)
        try container.encode(dark, forKey: .dark)
    }

    private enum CodingKeys: String, CodingKey {
        case light, dark
    }
}

struct ResolvedChargeBolt: Equatable, Sendable {
    var charging: ChargeBoltStyle
    var full: ChargeBoltStyle
    var chargingCustom: ChargeBoltCustomColors
    var fullCustom: ChargeBoltCustomColors
}

struct BluetoothDisplayRing: Codable, Equatable, Identifiable, Sendable {
    var id: UUID
    var parts: [BluetoothBatteryPart]
    var whenDisconnected: BluetoothDisconnectedStyle
    var whenIncomplete: BluetoothIncompleteStyle
    /// Center icon for a one-part or three-part ring.
    var glyph: GlyphSlot
    /// Nil follows the system dark or light ink. Used by one-part and three-part rings.
    var iconColor: RingIconRGB?
    /// While true, icons track the device model instead of a manual pick.
    var automaticIcons: Bool
    /// Icons for a two-part ring, one on each half.
    var sideGlyphs: [BluetoothBatteryPart: GlyphSlot]
    /// Custom half colors. Nil follows that half's battery color.
    var sideColors: [BluetoothBatteryPart: RingIconRGB]
    /// A saved ring color. Nil uses the battery color.
    var colorID: UUID?
    /// Per-part colors for a combined ring. Missing parts use `colorID`.
    var partColorIDs: [BluetoothBatteryPart: UUID]

    static func make(
        parts: [BluetoothBatteryPart],
        model: HeadphoneModel = .generic,
        whenDisconnected: BluetoothDisconnectedStyle = .hide
    ) -> BluetoothDisplayRing {
        let ordered = BluetoothBatteryPart.ordered(parts)
        var ring = BluetoothDisplayRing(
            id: UUID(),
            parts: ordered,
            whenDisconnected: whenDisconnected,
            whenIncomplete: .showRemaining,
            glyph: .system("headphones"),
            iconColor: nil,
            automaticIcons: true,
            sideGlyphs: [:],
            sideColors: [:],
            colorID: nil,
            partColorIDs: [:]
        )
        ring.applyAutomaticIcons(model: model)
        return ring
    }

    mutating func applyAutomaticIcons(model: HeadphoneModel) {
        guard automaticIcons else { return }
        glyph = HeadphoneSymbols.glyph(model: model, parts: parts)
        if parts.count == 2 {
            var sides: [BluetoothBatteryPart: GlyphSlot] = [:]
            for part in parts {
                sides[part] = HeadphoneSymbols.glyph(model: model, part: part)
            }
            sideGlyphs = sides
        }
    }

    func shownGlyph(model: HeadphoneModel, part: BluetoothBatteryPart) -> GlyphSlot {
        if automaticIcons { return HeadphoneSymbols.glyph(model: model, part: part) }
        return sideGlyphs[part] ?? HeadphoneSymbols.glyph(model: model, part: part)
    }

    func shownGlyph(model: HeadphoneModel, parts shown: [BluetoothBatteryPart]) -> GlyphSlot {
        if automaticIcons { return HeadphoneSymbols.glyph(model: model, parts: shown) }
        return glyph
    }

    private enum CodingKeys: String, CodingKey {
        case id, parts, whenDisconnected, whenIncomplete, glyph, iconColor
        case automaticIcons, sideGlyphs, sideColors, colorID, partColorIDs
    }

    init(
        id: UUID,
        parts: [BluetoothBatteryPart],
        whenDisconnected: BluetoothDisconnectedStyle,
        whenIncomplete: BluetoothIncompleteStyle,
        glyph: GlyphSlot,
        iconColor: RingIconRGB?,
        automaticIcons: Bool,
        sideGlyphs: [BluetoothBatteryPart: GlyphSlot],
        sideColors: [BluetoothBatteryPart: RingIconRGB],
        colorID: UUID?,
        partColorIDs: [BluetoothBatteryPart: UUID]
    ) {
        self.id = id
        self.parts = parts
        self.whenDisconnected = whenDisconnected
        self.whenIncomplete = whenIncomplete
        self.glyph = glyph
        self.iconColor = iconColor
        self.automaticIcons = automaticIcons
        self.sideGlyphs = sideGlyphs
        self.sideColors = sideColors
        self.colorID = colorID
        self.partColorIDs = partColorIDs
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        parts = try container.decode([BluetoothBatteryPart].self, forKey: .parts)
        whenDisconnected = try container.decode(BluetoothDisconnectedStyle.self, forKey: .whenDisconnected)
        whenIncomplete = try container.decodeIfPresent(BluetoothIncompleteStyle.self, forKey: .whenIncomplete) ?? .showRemaining
        glyph = try container.decode(GlyphSlot.self, forKey: .glyph)
        iconColor = try container.decodeIfPresent(RingIconRGB.self, forKey: .iconColor)
        sideGlyphs = try container.decodeIfPresent([BluetoothBatteryPart: GlyphSlot].self, forKey: .sideGlyphs) ?? [:]
        sideColors = try container.decodeIfPresent([BluetoothBatteryPart: RingIconRGB].self, forKey: .sideColors) ?? [:]
        colorID = try container.decodeIfPresent(UUID.self, forKey: .colorID)
        partColorIDs = try container.decodeIfPresent([BluetoothBatteryPart: UUID].self, forKey: .partColorIDs) ?? [:]
        if let stored = try container.decodeIfPresent(Bool.self, forKey: .automaticIcons) {
            automaticIcons = stored
        } else {
            automaticIcons = Self.isGeneric(glyph)
        }
    }

    private static func isGeneric(_ glyph: GlyphSlot) -> Bool {
        [
            "headphones", "airpods", "earbuds", "ear", "hearingdevice.ear",
            "battery.100", "battery.75", "bolt.fill"
        ].contains(glyph.name)
    }
}

enum BluetoothSpeakerStyle: Equatable, Sendable {
    case speaker
    case soundbar
    case homePod
    case homePodMini
}

enum HeadphoneModel: Equatable, Sendable {
    /// `artwork` is a filename in the system Bluetooth UI resources, used when SF Symbols has no drawing for that model.
    case airpods(generation: Int, artwork: String?)
    case airpodsPro(generation: Int)
    case airpodsMax
    case powerbeatsPro(generation: Int)
    case powerbeats3
    case powerbeats
    case studioBuds(plus: Bool)
    case fitPro
    case soloBuds
    case beatsHeadphones
    /// `apple` selects the Magic Mouse drawing when that SF Symbol exists.
    case mouse(apple: Bool)
    /// `apple` records a Magic Keyboard. The system symbol is the same outline keyboard.
    case keyboard(apple: Bool)
    /// `apple` records a Magic Trackpad. macOS has no dedicated trackpad symbol.
    case trackpad(apple: Bool)
    case speaker(BluetoothSpeakerStyle)
    case carAudio
    case gameController
    case earbuds
    case headset
    case hearingAid
    case phone
    case tablet
    case watch
    case pencil
    /// Unrecognized minor type: a generic radio symbol, not headphones.
    case other
    case generic

    static func detect(
        name: String,
        productID: String?,
        minorType: String? = nil,
        vendorID: String? = nil
    ) -> HeadphoneModel {
        if let id = normalizedID(productID), let known = productIDs[id] { return known }
        let text = name.lowercased()
        if text.contains("airpods max") || text.contains("airpod max") { return .airpodsMax }
        if text.contains("airpods pro") || text.contains("airpod pro") {
            if text.contains("pro 1") || text.contains("第一代") { return .airpodsPro(generation: 1) }
            if text.contains("pro 3") || text.contains("第三代") { return .airpodsPro(generation: 3) }
            return .airpodsPro(generation: 2)
        }
        if text.contains("powerbeats pro") {
            return .powerbeatsPro(generation: text.contains("pro 2") || text.contains("2") ? 2 : 1)
        }
        if text.contains("powerbeats 3") || text.contains("powerbeats3") { return .powerbeats3 }
        if text.contains("studio buds") { return .studioBuds(plus: text.contains("plus") || text.contains("+")) }
        if text.contains("fit pro") || text.contains("fitpro") { return .fitPro }
        if text.contains("solo buds") || text.contains("solobuds") { return .soloBuds }
        if text.contains("powerbeats") { return .powerbeats }
        if text.contains("beats") { return .beatsHeadphones }
        if text.contains("airpods") || text.contains("airpod") {
            if text.range(of: #"airpods\s*5"#, options: .regularExpression) != nil || text.contains("第五代") {
                return .airpods(generation: 5, artwork: "B868m.icns")
            }
            if text.range(of: #"airpods\s*4"#, options: .regularExpression) != nil || text.contains("第四代") {
                return .airpods(generation: 4, artwork: nil)
            }
            if text.range(of: #"airpods\s*3"#, options: .regularExpression) != nil || text.contains("第三代") {
                return .airpods(generation: 3, artwork: nil)
            }
            return .airpods(generation: 2, artwork: nil)
        }
        if let kind = classify(name: text, minorType: minorType, vendorID: vendorID) { return kind }
        return .generic
    }

    func symbolName(part: BluetoothBatteryPart) -> String {
        switch self {
        case .generic:
            return part == .box ? "battery.100" : "headphones"
        case .airpodsMax:
            return "airpods.max"
        case .airpods(let generation, _):
            switch part {
            case .left: return generation >= 4 ? "airpods.gen4.left" : (generation == 3 ? "airpod.gen3.left" : "airpod.left")
            case .right: return generation >= 4 ? "airpods.gen4.right" : (generation == 3 ? "airpod.gen3.right" : "airpod.right")
            case .box: return generation >= 4 ? "airpods.gen4.chargingcase.wireless" : (generation == 3 ? "airpods.gen3.chargingcase.wireless" : "airpods.chargingcase")
            case .single: return generation >= 4 ? "airpods.gen4" : (generation == 3 ? "airpods.gen3" : "airpods")
            }
        case .airpodsPro(let generation):
            let stem = generation <= 1 ? "airpods.pro.gen1" : (generation >= 3 ? "airpods.pro.gen3" : "airpods.pro")
            switch part {
            case .left: return stem + ".left"
            case .right: return stem + ".right"
            case .box: return stem + ".chargingcase.wireless"
            case .single: return stem
            }
        case .powerbeatsPro(let generation):
            let stem = generation >= 2 ? "beats.powerbeats.pro.2" : "beats.powerbeats.pro"
            switch part {
            case .left: return stem + ".left"
            case .right: return stem + ".right"
            case .box: return stem + ".chargingcase"
            case .single: return stem
            }
        case .powerbeats3:
            switch part {
            case .left: return "beats.powerbeats3.left"
            case .right: return "beats.powerbeats3.right"
            default: return "beats.powerbeats3"
            }
        case .powerbeats:
            switch part {
            case .left: return "beats.powerbeats.left"
            case .right: return "beats.powerbeats.right"
            default: return "beats.powerbeats"
            }
        case .studioBuds(let plus):
            let stem = plus ? "beats.studiobuds.plus" : "beats.studiobuds"
            switch part {
            case .left: return stem + ".left"
            case .right: return stem + ".right"
            case .box: return stem + ".chargingcase"
            case .single: return stem
            }
        case .fitPro:
            switch part {
            case .left: return "beats.fitpro.left"
            case .right: return "beats.fitpro.right"
            case .box: return "beats.fitpro.chargingcase"
            case .single: return "beats.fitpro"
            }
        case .soloBuds:
            switch part {
            case .left: return "beats.solobuds.left"
            case .right: return "beats.solobuds.right"
            case .box: return "beats.solobuds.chargingcase"
            case .single: return "beats.solobuds"
            }
        case .beatsHeadphones:
            return "beats.headphones"
        case .mouse(let apple):
            return apple ? "magicmouse" : "computermouse"
        case .keyboard:
            return "keyboard"
        case .trackpad:
            return "rectangle.and.hand.point.up.left"
        case .speaker(let style):
            switch style {
            case .speaker, .soundbar: return "hifispeaker"
            case .homePod: return "homepod"
            case .homePodMini: return "homepod.mini"
            }
        case .carAudio:
            return "car.front.waves.up"
        case .gameController:
            return "gamecontroller"
        case .earbuds:
            return "earbuds"
        case .headset:
            return "headset"
        case .hearingAid:
            return "hearingdevice.ear"
        case .phone:
            return "iphone"
        case .tablet:
            return "ipad"
        case .watch:
            return "applewatch"
        case .pencil:
            return "applepencil"
        case .other:
            return "dot.radiowaves.left.and.right"
        }
    }

    /// Preferred symbol first, then drawings that can stand in if that one is missing on this Mac.
    func symbolCandidates(part: BluetoothBatteryPart) -> [String] {
        let primary = symbolName(part: part)
        let extras: [String]
        switch self {
        case .mouse(let apple):
            extras = apple ? ["computermouse", "dot.radiowaves.left.and.right"] : ["dot.radiowaves.left.and.right"]
        case .keyboard, .gameController, .phone, .tablet, .watch, .pencil, .other:
            extras = ["dot.radiowaves.left.and.right"]
        case .trackpad:
            extras = ["hand.point.up.left", "dot.radiowaves.left.and.right"]
        case .speaker:
            extras = ["speaker.wave.2", "headphones"]
        case .carAudio:
            extras = ["car.top.radiowaves.front", "hifispeaker"]
        case .earbuds, .headset, .hearingAid, .generic:
            extras = ["headphones"]
        default:
            extras = []
        }
        var seen = Set<String>()
        return ([primary] + extras).filter { seen.insert($0).inserted }
    }

    func symbolCandidates(parts: [BluetoothBatteryPart]) -> [String] {
        if parts.count == 1, let part = parts.first { return symbolCandidates(part: part) }
        let combined = symbolName(parts: parts)
        let chain = symbolCandidates(part: parts.first ?? .single)
        var seen = Set<String>()
        return ([combined] + chain).filter { seen.insert($0).inserted }
    }

    /// AirPods and AirPods Pro use one earbud drawing only when that ear is the whole ring.
    var usesAirPodsBudIcons: Bool {
        switch self {
        case .airpods, .airpodsPro: return true
        default: return false
        }
    }

    func symbolName(parts: [BluetoothBatteryPart]) -> String {
        if usesAirPodsBudIcons {
            if parts.count == 1, let part = parts.first, part == .left || part == .right {
                return symbolName(part: part)
            }
            return symbolName(part: .single)
        }
        if parts.count == 1, let part = parts.first { return symbolName(part: part) }
        switch self {
        case .generic: return "headphones"
        case .airpodsMax: return "airpods.max"
        case .airpods(let generation, _):
            return generation >= 4 ? "airpods.gen4" : (generation == 3 ? "airpods.gen3" : "airpods")
        case .airpodsPro: return symbolName(part: .single)
        case .powerbeatsPro(let generation): return generation >= 2 ? "beats.powerbeats.pro.2" : "beats.powerbeats.pro"
        case .powerbeats3: return "beats.powerbeats3"
        case .powerbeats: return "beats.powerbeats"
        case .studioBuds(let plus): return plus ? "beats.studiobuds.plus" : "beats.studiobuds"
        case .fitPro: return "beats.fitpro"
        case .soloBuds: return "beats.solobuds"
        case .beatsHeadphones: return "beats.headphones"
        case .mouse, .keyboard, .trackpad, .speaker, .carAudio, .gameController, .earbuds, .headset, .hearingAid, .phone, .tablet, .watch, .pencil, .other:
            return symbolName(part: .single)
        }
    }

    func choiceNames() -> [String] {
        var names = [symbolName(parts: [.single, .left])]
        for part in [BluetoothBatteryPart.left, .right, .box, .single] {
            names.append(symbolName(part: part))
        }
        names.append(contentsOf: Self.pickerCatalog)
        var seen = Set<String>()
        return names.filter { seen.insert($0).inserted }
    }

    /// Every kind the ring can represent, offered in the icon picker for any device.
    static let pickerCatalog = [
        "keyboard",
        "magicmouse",
        "computermouse",
        "rectangle.and.hand.point.up.left",
        "headphones",
        "earbuds",
        "headset",
        "hifispeaker",
        "homepod",
        "homepod.mini",
        "car.front.waves.up",
        "gamecontroller",
        "hearingdevice.ear",
        "iphone",
        "ipad",
        "applewatch",
        "applepencil",
        "dot.radiowaves.left.and.right",
    ]

    /// Kinds other than AirPods and Beats. Those stay on the name and product-id path above.
    private static func classify(name: String, minorType: String?, vendorID: String?) -> HeadphoneModel? {
        let minor = minorType?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
        let apple = isAppleVendor(vendorID)
        if isCarAudio(name: name, minor: minor) { return .carAudio }
        if isTrackpad(name: name, minor: minor) {
            return .trackpad(apple: apple || name.contains("magic trackpad") || name.contains("妙控板") || minor.contains("magic"))
        }
        if isMouse(name: name, minor: minor) {
            return .mouse(apple: apple || name.contains("magic mouse") || name.contains("妙控鼠"))
        }
        if isKeyboard(name: name, minor: minor) {
            return .keyboard(apple: apple || name.contains("magic keyboard") || name.contains("妙控键盘"))
        }
        if name.contains("homepod") {
            return .speaker(name.contains("mini") ? .homePodMini : .homePod)
        }
        if name.contains("soundbar") || name.contains("sound bar") || name.contains("回音壁") {
            return .speaker(.soundbar)
        }
        if isSpeaker(name: name, minor: minor) { return .speaker(.speaker) }
        if isGameController(name: name, minor: minor) { return .gameController }
        if isHearingAid(name: name, minor: minor) { return .hearingAid }
        if isEarbuds(name) { return .earbuds }
        if name.contains("headset") || name.contains("耳麦") { return .headset }
        if name.contains("iphone") { return .phone }
        if name.contains("ipad") { return .tablet }
        if name.contains("apple watch") || name.contains("applewatch") { return .watch }
        if name.contains("apple pencil") || name.contains("applepencil") { return .pencil }
        if !minor.isEmpty, !isHeadphoneMinor(minor) { return .other }
        return nil
    }

    private static func isCarAudio(name: String, minor: String) -> Bool {
        if minor.contains("car") { return true }
        let cues = ["car audio", "carplay", "car stereo", "车载", "车机", "汽车音响"]
        return cues.contains { name.contains($0) }
    }

    private static func isTrackpad(name: String, minor: String) -> Bool {
        minor.contains("trackpad") || minor.contains("touchpad")
            || name.contains("trackpad") || name.contains("touchpad")
            || name.contains("触控板") || name.contains("妙控板")
    }

    private static func isMouse(name: String, minor: String) -> Bool {
        minor.contains("mouse") || minor.contains("pointing")
            || name.contains("mouse") || name.contains("鼠标") || name.contains("妙控鼠")
    }

    private static func isKeyboard(name: String, minor: String) -> Bool {
        minor.contains("keyboard") || name.contains("keyboard") || name.contains("键盘") || name.contains("妙控键盘")
    }

    private static func isSpeaker(name: String, minor: String) -> Bool {
        minor == "speaker" || minor.contains("loudspeaker") || minor.contains("hifi") || minor.contains("hi-fi")
            || name.contains("speaker") || name.contains("音箱") || name.contains("音响") || name.contains("喇叭")
    }

    private static func isGameController(name: String, minor: String) -> Bool {
        minor.contains("game") || minor.contains("joystick")
            || name.contains("gamepad") || name.contains("joystick")
            || name.contains("xbox") || name.contains("dualsense") || name.contains("dualshock")
            || name.contains("手柄")
    }

    private static func isHearingAid(name: String, minor: String) -> Bool {
        minor.contains("hearing") || name.contains("hearing aid") || name.contains("助听器")
    }

    private static func isEarbuds(_ name: String) -> Bool {
        name.contains("earbud") || name.contains("earbuds") || name.contains("buds")
            || name.contains("入耳") || name.contains("真无线")
    }

    /// Headset and Headphones minor classes are both worn audio. A boom-mic symbol is only for an explicit headset name.
    private static func isHeadphoneMinor(_ minor: String) -> Bool {
        minor.contains("headphone") || minor.contains("headset") || minor.contains("audio")
    }

    /// Apple's Bluetooth company id is `0x004C`. Magic Mouse reports the USB vendor id `0x05AC` instead.
    private static func isAppleVendor(_ raw: String?) -> Bool {
        guard var text = raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), !text.isEmpty else { return false }
        if text.hasPrefix("0x") { text.removeFirst(2) }
        while text.first == "0" { text.removeFirst() }
        return text == "4c" || text == "5ac"
    }

    private static let productIDs: [String: HeadphoneModel] = [
        "2002": .airpods(generation: 1, artwork: nil),
        "200f": .airpods(generation: 2, artwork: nil),
        "2013": .airpods(generation: 3, artwork: nil),
        "2030": .airpods(generation: 5, artwork: "B868m.icns"),
        "2032": .airpods(generation: 5, artwork: "B868m.icns"),
        "2036": .airpods(generation: 5, artwork: "B868e.icns"),
        "2037": .airpods(generation: 5, artwork: "B868e.icns"),
        "200e": .airpodsPro(generation: 1),
        "2014": .airpodsPro(generation: 2),
        "2024": .airpodsPro(generation: 2),
        "2027": .airpodsPro(generation: 3),
        "200a": .airpodsMax
    ]

    private static func normalizedID(_ raw: String?) -> String? {
        guard var text = raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), !text.isEmpty else { return nil }
        if text.hasPrefix("0x") { text.removeFirst(2) }
        if text.allSatisfy(\.isNumber), let value = Int(text), value >= 0x1000 {
            return String(format: "%x", value)
        }
        return text
    }
}

struct BluetoothRingDevice: Codable, Equatable, Identifiable, Sendable {
    var address: String
    var name: String
    /// Shown on the ring when set. Empty keeps the name reported by the device.
    var customName: String? = nil
    /// True when the device reports left, right, or a case, not one battery.
    var multi: Bool
    var rings: [BluetoothDisplayRing]
    var productID: String?
    /// `system_profiler` `device_minorType`, such as Keyboard, Mouse, or Speaker.
    var minorType: String?
    /// `system_profiler` `device_vendorID`. Apple uses `0x004C`, and some Apple accessories report `0x05AC`.
    var vendorID: String?

    var id: String { address }
    var displayName: String {
        let trimmed = customName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? name : trimmed
    }
    var model: HeadphoneModel {
        HeadphoneModel.detect(name: name, productID: productID, minorType: minorType, vendorID: vendorID)
    }

    private enum CodingKeys: String, CodingKey {
        case address, name, customName, multi, rings, parts, whenDisconnected, productID, minorType, vendorID
    }

    init(
        address: String,
        name: String,
        multi: Bool,
        rings: [BluetoothDisplayRing],
        productID: String? = nil,
        minorType: String? = nil,
        vendorID: String? = nil
    ) {
        self.address = address
        self.name = name
        self.multi = multi
        self.rings = rings
        self.productID = productID
        self.minorType = minorType
        self.vendorID = vendorID
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        address = try container.decode(String.self, forKey: .address)
        name = try container.decode(String.self, forKey: .name)
        customName = try container.decodeIfPresent(String.self, forKey: .customName)
        if let rings = try container.decodeIfPresent([BluetoothDisplayRing].self, forKey: .rings) {
            self.rings = rings
            multi = try container.decodeIfPresent(Bool.self, forKey: .multi)
                ?? rings.contains { ring in ring.parts.contains { $0 != .single } }
        } else {
            let parts = try container.decodeIfPresent([BluetoothBatteryPart].self, forKey: .parts) ?? []
            let style = try container.decodeIfPresent(BluetoothDisconnectedStyle.self, forKey: .whenDisconnected) ?? .hide
            let chosen = parts.isEmpty ? [BluetoothBatteryPart.single] : BluetoothBatteryPart.ordered(parts)
            multi = chosen.contains { $0 != .single }
            rings = chosen.map { BluetoothDisplayRing.make(parts: [$0], whenDisconnected: style) }
        }
        productID = try container.decodeIfPresent(String.self, forKey: .productID)
        minorType = try container.decodeIfPresent(String.self, forKey: .minorType)
        vendorID = try container.decodeIfPresent(String.self, forKey: .vendorID)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(address, forKey: .address)
        try container.encode(name, forKey: .name)
        try container.encodeIfPresent(customName, forKey: .customName)
        try container.encode(multi, forKey: .multi)
        try container.encode(rings, forKey: .rings)
        try container.encodeIfPresent(productID, forKey: .productID)
        try container.encodeIfPresent(minorType, forKey: .minorType)
        try container.encodeIfPresent(vendorID, forKey: .vendorID)
    }
}

struct RingItem: Codable, Equatable, Hashable, Identifiable, Sendable {
    var slot: RingSlot?
    var address: String?
    var ringID: UUID?
    /// Older saves named one part instead of a display ring.
    var part: BluetoothBatteryPart?
    /// A user command whose stdout contains a number.
    var commandID: UUID?
    /// An iPhone, iPad, or Apple Watch the user keeps in the ring layout.
    var mobileID: String? = nil

    var id: String {
        if let mobileID { return "mobile:\(mobileID)" }
        if let slot { return "slot:\(slot.rawValue)" }
        if let commandID { return "command:\(commandID.uuidString)" }
        if let ringID { return "device:\(address ?? ""):\(ringID.uuidString)" }
        return "device:\(address ?? ""):\(part?.rawValue ?? "")"
    }

    static func slot(_ slot: RingSlot) -> RingItem {
        RingItem(slot: slot, address: nil, ringID: nil, part: nil, commandID: nil)
    }

    static func bluetooth(address: String, ringID: UUID) -> RingItem {
        RingItem(slot: nil, address: address, ringID: ringID, part: nil, commandID: nil)
    }

    static func command(_ id: UUID) -> RingItem {
        RingItem(slot: nil, address: nil, ringID: nil, part: nil, commandID: id)
    }

    static func mobile(_ id: String) -> RingItem {
        RingItem(slot: nil, address: nil, ringID: nil, part: nil, commandID: nil, mobileID: id)
    }

    var ringSlot: RingSlot? { slot }
}

struct BluetoothSeenDevice: Equatable, Identifiable, Sendable {
    var address: String
    var name: String
    var connected: Bool
    var levels: [BluetoothBatteryPart: Int]
    /// Parts whose battery is currently charging. Empty when the source does not say.
    var charging: Set<BluetoothBatteryPart>
    var productID: String?
    var minorType: String?
    var vendorID: String?

    init(
        address: String,
        name: String,
        connected: Bool,
        levels: [BluetoothBatteryPart: Int],
        charging: Set<BluetoothBatteryPart> = [],
        productID: String? = nil,
        minorType: String? = nil,
        vendorID: String? = nil
    ) {
        self.address = address
        self.name = name
        self.connected = connected
        self.levels = levels
        self.charging = charging
        self.productID = productID
        self.minorType = minorType
        self.vendorID = vendorID
    }

    var id: String { address }
    var reportedParts: Set<BluetoothBatteryPart> { Set(levels.keys) }
    var isMulti: Bool { levels.keys.contains { $0 != .single } }
    var model: HeadphoneModel {
        HeadphoneModel.detect(name: name, productID: productID, minorType: minorType, vendorID: vendorID)
    }
}

struct BluetoothRingFace: Equatable, Sendable {
    var parts: [BluetoothBatteryPart]
    var levels: [BluetoothBatteryPart: Int]
    var isPlaceholder: Bool
    var charging: Set<BluetoothBatteryPart> = []
}

enum RingBoard {
    static func migratedRows(order: [RingSlot], twoRows: Bool) -> [[RingItem]] {
        let items = order.map(RingItem.slot)
        guard twoRows, items.count >= 2 else { return [items] }
        let columns = (items.count + 1) / 2
        return [Array(items.prefix(columns)), Array(items.dropFirst(columns))].filter { !$0.isEmpty }
    }

    static func face(
        ring: BluetoothDisplayRing,
        connected _: Bool,
        levels: [BluetoothBatteryPart: Int],
        charging: Set<BluetoothBatteryPart> = []
    ) -> BluetoothRingFace? {
        let wanted = BluetoothBatteryPart.ordered(ring.parts)
        guard !wanted.isEmpty else { return nil }
        let available = wanted.filter { levels[$0] != nil }
        // A closed AirPods case is not a classic connection, but the system still
        // reports a battery. Hide only when there is no reading at all.
        if available.isEmpty {
            switch ring.whenDisconnected {
            case .hide:
                return nil
            case .empty:
                return BluetoothRingFace(parts: wanted, levels: [:], isPlaceholder: true, charging: [])
            }
        }
        if available.count < wanted.count, ring.whenIncomplete == .hide {
            return nil
        }
        let shown = available.count < wanted.count ? available : wanted
        let kept = Dictionary(uniqueKeysWithValues: shown.compactMap { part -> (BluetoothBatteryPart, Int)? in
            guard let level = levels[part] else { return nil }
            return (part, level)
        })
        let chargingShown = charging.intersection(Set(shown))
        return BluetoothRingFace(parts: shown, levels: kept, isPlaceholder: false, charging: chargingShown)
    }

    /// Rows actually drawn. A row whose rings are all hidden is dropped.
    static func visibleRows(
        rows: [[RingItem]],
        devices: [BluetoothRingDevice],
        seen: [BluetoothSeenDevice]
    ) -> [[RingItem]] {
        let saved = Dictionary(uniqueKeysWithValues: devices.map { ($0.address, $0) })
        let live = Dictionary(uniqueKeysWithValues: seen.map { ($0.address, $0) })
        return rows.compactMap { row in
            let kept = row.filter { item in
                if item.mobileID != nil { return true }
                if item.commandID != nil { return true }
                guard item.slot == nil else { return true }
                return resolve(item, saved: saved).flatMap { ring in
                    let reading = item.address.flatMap { live[$0] }
                    return face(
                        ring: ring,
                        connected: reading?.connected == true,
                        levels: reading?.levels ?? [:]
                    )
                } != nil
            }
            return kept.isEmpty ? nil : kept
        }
    }

    static func resolve(_ item: RingItem, devices: [BluetoothRingDevice]) -> BluetoothDisplayRing? {
        resolve(item, saved: Dictionary(uniqueKeysWithValues: devices.map { ($0.address, $0) }))
    }

    private static func resolve(
        _ item: RingItem,
        saved: [String: BluetoothRingDevice]
    ) -> BluetoothDisplayRing? {
        guard let address = item.address, let device = saved[address] else { return nil }
        if let ringID = item.ringID {
            return device.rings.first { $0.id == ringID }
        }
        if let part = item.part {
            return device.rings.first { $0.parts == [part] }
        }
        return nil
    }

    /// Point old part-based row items at the rings created for those parts.
    static func linkedRows(_ rows: [[RingItem]], devices: [BluetoothRingDevice]) -> [[RingItem]] {
        rows.map { row in
            row.compactMap { item in
                guard item.slot == nil, item.ringID == nil, item.commandID == nil else { return item }
                guard let address = item.address, let ring = resolve(item, devices: devices) else { return nil }
                return .bluetooth(address: address, ringID: ring.id)
            }
        }
    }
}

struct CommandRingStop: Codable, Equatable, Sendable {
    var value: Double
    var percent: Double
}

enum CommandRingScale: String, Codable, CaseIterable, Identifiable, Sendable {
    /// Minimum and maximum map linearly onto an empty and a full ring.
    case range
    /// One number sits at half a ring. Zero and larger values approach the ends, like network speed.
    case midpoint
    /// The user lists values and the percents they should show.
    case stops

    var id: String { rawValue }
}

struct CommandRing: Codable, Equatable, Identifiable, Sendable {
    var id: UUID
    var name: String
    var command: String
    var scale: CommandRingScale
    var minimum: Double
    var maximum: Double
    var midpoint: Double
    var stops: [CommandRingStop]

    enum CodingKeys: String, CodingKey {
        case id, name, command, scale, minimum, maximum, midpoint, stops
    }

    static func make(
        name: String,
        command: String,
        scale: CommandRingScale,
        minimum: Double,
        maximum: Double,
        midpoint: Double,
        stops: [CommandRingStop]
    ) -> CommandRing {
        CommandRing(
            id: UUID(),
            name: name,
            command: command,
            scale: scale,
            minimum: minimum,
            maximum: maximum,
            midpoint: midpoint,
            stops: stops
        )
    }

    /// Ring fill, 0...100, for a number printed by the command.
    func percent(for value: Double) -> Double {
        switch scale {
        case .range:
            let span = maximum - minimum
            guard span != 0, span.isFinite else { return value <= minimum ? 0 : 100 }
            return min(100, max(0, (value - minimum) / span * 100))
        case .midpoint:
            return NetworkRateFormat.ringPercent(bytesPerSecond: value, centerBytesPerSecond: midpoint)
        case .stops:
            let ordered = stops.sorted { $0.value < $1.value }
            guard let first = ordered.first else { return 0 }
            guard value > first.value else { return min(100, max(0, first.percent)) }
            guard let last = ordered.last, value < last.value else {
                return min(100, max(0, ordered.last?.percent ?? 0))
            }
            for index in ordered.indices.dropLast() {
                let left = ordered[index]
                let right = ordered[index + 1]
                guard value <= right.value else { continue }
                let span = right.value - left.value
                guard span != 0 else { return min(100, max(0, right.percent)) }
                let t = (value - left.value) / span
                return min(100, max(0, left.percent + (right.percent - left.percent) * t))
            }
            return min(100, max(0, last.percent))
        }
    }

    init(
        id: UUID,
        name: String,
        command: String,
        scale: CommandRingScale,
        minimum: Double,
        maximum: Double,
        midpoint: Double,
        stops: [CommandRingStop]
    ) {
        self.id = id
        self.name = name
        self.command = command
        self.scale = scale
        self.minimum = minimum
        self.maximum = maximum
        self.midpoint = midpoint
        self.stops = stops
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        command = try container.decode(String.self, forKey: .command)
        scale = try container.decodeIfPresent(CommandRingScale.self, forKey: .scale) ?? .range
        minimum = try container.decodeIfPresent(Double.self, forKey: .minimum) ?? 0
        maximum = try container.decodeIfPresent(Double.self, forKey: .maximum) ?? 100
        midpoint = try container.decodeIfPresent(Double.self, forKey: .midpoint) ?? 50
        stops = try container.decodeIfPresent([CommandRingStop].self, forKey: .stops)
            ?? [CommandRingStop(value: 0, percent: 0), CommandRingStop(value: 100, percent: 100)]
    }
}

enum CommandRingRunner {
    static func firstNumber(in text: String) -> Double? {
        let pattern = #"-?(?:\d+\.\d+|\d+|\.\d+)"#
        guard let match = text.range(of: pattern, options: .regularExpression) else { return nil }
        return Double(text[match])
    }

    static func value(command: String) -> Double? {
        let trimmed = command.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/zsh")
        process.arguments = ["-c", trimmed]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        let box = Collected()
        pipe.fileHandleForReading.readabilityHandler = { handle in
            let chunk = handle.availableData
            guard !chunk.isEmpty else { return }
            box.append(chunk)
        }
        do {
            try process.run()
        } catch {
            pipe.fileHandleForReading.readabilityHandler = nil
            return nil
        }
        let group = DispatchGroup()
        group.enter()
        process.terminationHandler = { _ in group.leave() }
        if group.wait(timeout: .now() + 2) == .timedOut {
            process.terminate()
            group.wait()
        }
        pipe.fileHandleForReading.readabilityHandler = nil
        let text = String(data: box.data, encoding: .utf8) ?? ""
        return firstNumber(in: text)
    }
}

private final class Collected: @unchecked Sendable {
    private let lock = NSLock()
    private var storage = Data()
    func append(_ chunk: Data) {
        lock.lock()
        if storage.count < 8192 { storage.append(chunk) }
        lock.unlock()
    }
    var data: Data {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }
}
