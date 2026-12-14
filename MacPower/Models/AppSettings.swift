import Foundation
import Observation

enum PopoverBlock: String, CaseIterable, Identifiable, Codable, Sendable {
    case rings
    case flow
    case topApps
    case lowPower
    case localIP
    case batteryCycle
    case settings

    var id: String { rawValue }

    var localizationKey: String {
        switch self {
        case .rings: "settings.tab.rings"
        case .flow: "settings.tab.flow"
        case .topApps: "settings.tab.topApps"
        case .lowPower: "settings.tab.lowPower"
        case .localIP: "settings.tab.localIP"
        case .batteryCycle: "settings.tab.batteryCycle"
        case .settings: "settings.title"
        }
    }

    var settingsHost: SettingsButtonHost? {
        switch self {
        case .rings: .rings
        case .flow: .flow
        case .topApps: .topApps
        case .lowPower: .lowPower
        case .localIP: .localIP
        case .batteryCycle: .batteryCycle
        case .settings: nil
        }
    }
}

/// One row in the panel order. Dividers are separate values so several lines can sit in the list.
/// Block names stay the existing raw values; a divider is `divider:` plus its own id.
enum PopoverEntry: Identifiable, Equatable, Hashable, Sendable {
    case block(PopoverBlock)
    case divider(UUID)

    static let dividerPrefix = "divider:"

    var id: String { rawValue }

    var block: PopoverBlock? {
        guard case .block(let block) = self else { return nil }
        return block
    }

    var isDivider: Bool {
        if case .divider = self { return true }
        return false
    }

    var rawValue: String {
        switch self {
        case .block(let block):
            block.rawValue
        case .divider(let id):
            Self.dividerPrefix + id.uuidString
        }
    }

    init?(rawValue: String) {
        if let block = PopoverBlock(rawValue: rawValue) {
            self = .block(block)
            return
        }
        guard rawValue.hasPrefix(Self.dividerPrefix) else { return nil }
        let token = String(rawValue.dropFirst(Self.dividerPrefix.count))
        guard let id = UUID(uuidString: token) else { return nil }
        self = .divider(id)
    }
}

/// One row in the ring settings list. Hidden built-in rings stay here so their switch remains.
struct RingLayoutEntry: Identifiable, Equatable {
    enum Kind: Equatable {
        case slot(RingSlot)
        case bluetooth(address: String, ringID: UUID)
        case lineBreak(UUID)
    }

    var kind: Kind

    var id: String {
        switch kind {
        case .slot(let slot):
            return "slot:\(slot.rawValue)"
        case .bluetooth(let address, let ringID):
            return "device:\(address):\(ringID.uuidString)"
        case .lineBreak(let id):
            return "break:\(id.uuidString)"
        }
    }
}

@Observable
final class AppSettings {
    static let defaultRingOrder: [RingSlot] = [.battery, .cpu, .gpu, .memory, .disk, .speedPair]

    private static func restoredRingOrder(from defaults: UserDefaults) -> [RingSlot] {
        let stored = defaults.stringArray(forKey: Keys.visibleRings)?.compactMap(RingSlot.init(rawValue:)) ?? []
        if stored.isEmpty {
            return defaultRingOrder
        }
        var seen = Set<RingSlot>()
        var order = stored.filter { seen.insert($0).inserted }
        if order.isEmpty {
            order = defaultRingOrder
        } else if !defaults.bool(forKey: Keys.ringOrderMigrated) {
            let showDownload = defaults.object(forKey: Keys.showDownloadSpeed) == nil
                || defaults.bool(forKey: Keys.showDownloadSpeed)
            let showUpload = defaults.object(forKey: Keys.showUploadSpeed) == nil
                || defaults.bool(forKey: Keys.showUploadSpeed)
            if showDownload, !order.contains(.download) { order.append(.download) }
            if showUpload, !order.contains(.upload) { order.append(.upload) }
        }
        // One-shot: existing saved orders predate this ring, so show it once.
        // A later hide is stored without the slot and is left alone.
        if !defaults.bool(forKey: Keys.thermalStateRingMigrated) {
            if !order.contains(.thermalState) {
                order.append(.thermalState)
            }
            defaults.set(order.map(\.rawValue), forKey: Keys.visibleRings)
            defaults.set(true, forKey: Keys.thermalStateRingMigrated)
        }
        return order
    }
    private enum Keys {
        static let iconStyle = "iconStyle"
        static let iconOutlined = "iconOutlined"
        static let digitPlacement = "digitPlacement"
        static let menuBarTint = "menuBarTint"
        static let menuBarLowPowerIcon = "menuBarLowPowerIcon"
        static let menuBarLowPowerShare = "menuBarLowPowerShare"
        static let menuBarLowPowerBasis = "menuBarLowPowerBasis"
        static let menuBarLowPowerSide = "menuBarLowPowerSide"
        static let palette = "palette"
        static let ringTint = "ringTint"
        static let flowTint = "flowTint"
        static let ringIcons = "ringIcons"
        static let flowIcons = "flowIcons"
        static let savedTintLibrary = "savedTintLibrary"
        static let savedIconLibrary = "savedIconLibrary"
        static let menuBarActiveSavedTint = "menuBarActiveSavedTint"
        static let ringActiveSavedTint = "ringActiveSavedTint"
        static let flowActiveSavedTint = "flowActiveSavedTint"
        static let ringActiveSavedIcon = "ringActiveSavedIcon"
        static let flowActiveSavedIcon = "flowActiveSavedIcon"
        static let lowBatteryTintEnabled = "lowBatteryTintEnabled"
        static let showChargeGlyphs = "showChargeGlyphs"
        static let motionStyle = "motionStyle"
        static let motionFrameRate = "motionFrameRate"
        static let pulseFlowIcons = "pulseFlowIcons"
        static let flowIconScale = "flowIconScale"
        static let showPopoverArrow = "showPopoverArrow"
        static let showStatusRings = "showStatusRings"
        static let twoRingRows = "twoRingRows"
        static let ringOddRow = "ringOddRow"
        static let ringRows = "ringRows"
        static let bluetoothRingDevices = "bluetoothRingDevices"
        static let mobileRings = "mobileRings"
        static let commandRings = "commandRings"
        static let commandRingInterval = "commandRingInterval"
        static let slotIconColors = "slotIconColors"
        static let ringChargeBadges = "ringChargeBadges"
        static let ringCaptionLayouts = "ringCaptionLayouts"
        static let fullChargeBadge = "fullChargeBadge"
        static let chargeBoltStyle = "chargeBoltStyle"
        static let fullChargeBoltStyle = "fullChargeBoltStyle"
        static let chargeBoltCustom = "chargeBoltCustom"
        static let fullChargeBoltCustom = "fullChargeBoltCustom"
        static let visibleRings = "visibleRings"
        static let showDownloadSpeed = "showDownloadSpeed"
        static let showUploadSpeed = "showUploadSpeed"
        static let ringOrderMigrated = "ringOrderMigrated"
        static let thermalStateRingMigrated = "thermalStateRingMigrated"
        static let ringCatalog = "ringCatalog"
        static let showEnergyFlow = "showEnergyFlow"
        static let showTopApps = "showTopApps"
        static let showLowPower = "showLowPower"
        static let lowPowerStrategy = "lowPowerStrategy"
        static let lowPowerButtonLayout = "lowPowerButtonLayout"
        static let lowPowerButtonVisibility = "lowPowerButtonVisibility"
        static let lowPowerButtonColor = "lowPowerButtonColor"
        static let lowPowerButtonTintExtent = "lowPowerButtonTintExtent"
        static let lowPowerButtonCustomColor = "lowPowerButtonCustomColor"
        static let showLocalIP = "showLocalIP"
        static let showBatteryCycle = "showBatteryCycle"
        static let batteryCapacityStyle = "batteryCapacityStyle"
        static let ipScopes = "ipScopes"
        static let ipFamilies = "ipFamilies"
        static let popoverOrder = "popoverOrder"
        static let topAppWindowMinutes = "topAppWindowMinutes"
        static let topAppIntervalSeconds = "topAppIntervalSeconds"
        static let topAppLimit = "topAppLimit"
        static let topAppsChart = "topAppsChart"
        static let downloadHalfKilobytes = "downloadHalfKilobytes"
        static let uploadHalfKilobytes = "uploadHalfKilobytes"
        static let temperatureHalfCelsius = "temperatureHalfCelsius"
        static let temperatureUnit = "temperatureUnit"
        static let swapHalfMegabytes = "swapHalfMegabytes"
        static let compressorHalfMegabytes = "compressorHalfMegabytes"
        static let overflowHalfMegabytes = "overflowHalfMegabytes"
        static let didSplitSwapCompressor = "didSplitSwapCompressor"
        static let didOfferOverflowRing = "didOfferOverflowRing"
        static let thermalNominalPercent = "thermalNominalPercent"
        static let thermalFairPercent = "thermalFairPercent"
        static let thermalSeriousPercent = "thermalSeriousPercent"
        static let thermalCriticalPercent = "thermalCriticalPercent"
        static let settingsButtonPlacement = "settingsButtonPlacement"
        static let settingsButtonHost = "settingsButtonHost"
        static let showSettingsBlock = "showSettingsBlock"
        static let automaticallyCheckForUpdates = "automaticallyCheckForUpdates"
        static let language = "appLanguage"
        static let appleLanguages = "AppleLanguages"
        static let legacyEnergyMotion = "energyMotion"
    }

    @ObservationIgnored
    private let store: UserDefaults

    /// Menu-bar glyph fields changed (outline / digits / tint / charge glyphs).
    /// Wired by `AppState` so we never need a polling snapshot watch.
    @ObservationIgnored
    var onMenuBarChromeChange: (() -> Void)?

    /// Sampling window, interval, count, or the top-apps switch changed.
    @ObservationIgnored
    var onTopAppSamplingChange: (() -> Void)?

    /// Local IP block visibility or which address kinds to show.
    @ObservationIgnored
    var onLocalIPChange: (() -> Void)?

    /// Saved Bluetooth rings were added or removed, so sampling can start or stop.
    @ObservationIgnored
    var onBluetoothDevicesChange: (() -> Void)?

    static let defaultTopAppWindowMinutes = 3
    static let defaultTopAppIntervalSeconds = 30
    static let defaultTopAppLimit = 3
    static let topAppWindowRange = 1...30
    static let topAppIntervalRange = 5...120
    static let topAppLimitRange = 1...12
    static let halfSpeedRange = 64...102_400
    static let defaultHalfSpeedKilobytes = 1024
    static let temperatureHalfRange = 10...80
    static let defaultTemperatureHalfCelsius = 30
    static let swapHalfRange = 256...262_144
    static let swapHalfStep = 256
    static let thermalPercentRange = 0...100

    var iconOutlined: Bool {
        didSet {
            store.set(iconOutlined, forKey: Keys.iconOutlined)
            store.set(iconStyle.rawValue, forKey: Keys.iconStyle)
            onMenuBarChromeChange?()
        }
    }

    var digitPlacement: MenuBarDigitPlacement {
        didSet {
            store.set(digitPlacement.rawValue, forKey: Keys.digitPlacement)
            store.set(iconStyle.rawValue, forKey: Keys.iconStyle)
            onMenuBarChromeChange?()
        }
    }

    var iconStyle: MenuBarIconStyle {
        MenuBarIconStyle.from(outlined: iconOutlined, digits: digitPlacement)
    }

    var menuBarTint: MenuBarTintScheme {
        didSet {
            persistTint()
            onMenuBarChromeChange?()
        }
    }

    /// How Low Power Mode shares the menu-bar battery with the level colors.
    var menuBarLowPowerIcon: MenuBarLowPowerIconMode {
        didSet {
            store.set(menuBarLowPowerIcon.rawValue, forKey: Keys.menuBarLowPowerIcon)
            onMenuBarChromeChange?()
        }
    }

    /// Width of the blended low-power strip, as a percent.
    var menuBarLowPowerShare: Int {
        didSet {
            let clamped = min(80, max(1, menuBarLowPowerShare))
            if clamped != menuBarLowPowerShare {
                menuBarLowPowerShare = clamped
                return
            }
            store.set(clamped, forKey: Keys.menuBarLowPowerShare)
            onMenuBarChromeChange?()
        }
    }

    var menuBarLowPowerBasis: MenuBarLowPowerShareBasis {
        didSet {
            store.set(menuBarLowPowerBasis.rawValue, forKey: Keys.menuBarLowPowerBasis)
            onMenuBarChromeChange?()
        }
    }

    var menuBarLowPowerSide: MenuBarLowPowerShareSide {
        didSet {
            store.set(menuBarLowPowerSide.rawValue, forKey: Keys.menuBarLowPowerSide)
            onMenuBarChromeChange?()
        }
    }

    var palette: ThemePalette {
        didSet { store.set(palette.rawValue, forKey: Keys.palette) }
    }

    var ringTint: RingTintSettings {
        didSet {
            persistRingTint()
        }
    }

    var flowTint: FlowTintSettings {
        didSet {
            persistFlowTint()
        }
    }

    var ringIcons: RingIconSettings {
        didSet { persistRingIcons() }
    }

    var flowIcons: FlowIconSettings {
        didSet { persistFlowIcons() }
    }

    var savedTintLibrary: SavedTintLibrary {
        didSet { persistSavedTintLibrary() }
    }

    var savedIconLibrary: SavedIconLibrary {
        didSet { persistSavedIconLibrary() }
    }

    var menuBarActiveSavedID: UUID? {
        didSet { store.set(menuBarActiveSavedID?.uuidString, forKey: Keys.menuBarActiveSavedTint) }
    }

    var ringActiveSavedID: UUID? {
        didSet { store.set(ringActiveSavedID?.uuidString, forKey: Keys.ringActiveSavedTint) }
    }

    var flowActiveSavedID: UUID? {
        didSet { store.set(flowActiveSavedID?.uuidString, forKey: Keys.flowActiveSavedTint) }
    }

    var ringActiveSavedIconID: UUID? {
        didSet { store.set(ringActiveSavedIconID?.uuidString, forKey: Keys.ringActiveSavedIcon) }
    }

    var flowActiveSavedIconID: UUID? {
        didSet { store.set(flowActiveSavedIconID?.uuidString, forKey: Keys.flowActiveSavedIcon) }
    }

    @ObservationIgnored
    private var isApplyingSavedTint = false

    @ObservationIgnored
    private var isApplyingSavedIcon = false

    var showChargeGlyphs: Bool {
        didSet {
            store.set(showChargeGlyphs, forKey: Keys.showChargeGlyphs)
            onMenuBarChromeChange?()
        }
    }

    var motionStyle: EnergyMotionStyle {
        didSet { store.set(motionStyle.rawValue, forKey: Keys.motionStyle) }
    }

    var motionFrameRate: EnergyMotionFrameRate {
        didSet { store.set(motionFrameRate.rawValue, forKey: Keys.motionFrameRate) }
    }

    var pulseFlowIcons: Bool {
        didSet { store.set(pulseFlowIcons, forKey: Keys.pulseFlowIcons) }
    }

    /// Shared size of the glyphs drawn on the energy ribbon. 1 is the default.
    /// Typed values may sit outside the slider; the slider pins to its own ends.
    static let flowIconScaleBounds: ClosedRange<Double> = 0.1...10
    static let flowIconScaleSliderBounds: ClosedRange<Double> = 0.5...2.5

    var flowIconScale: Double {
        didSet {
            let clamped = min(max(flowIconScale, Self.flowIconScaleBounds.lowerBound), Self.flowIconScaleBounds.upperBound)
            if clamped != flowIconScale {
                flowIconScale = clamped
                return
            }
            store.set(flowIconScale, forKey: Keys.flowIconScale)
        }
    }

    var showPopoverArrow: Bool {
        didSet { store.set(showPopoverArrow, forKey: Keys.showPopoverArrow) }
    }

    var showStatusRings: Bool {
        didSet { commitPopoverVisibility(.rings, key: Keys.showStatusRings) }
    }

    /// When set, rings and the settings button split into two rows.
    var twoRingRows: Bool {
        didSet { store.set(twoRingRows, forKey: Keys.twoRingRows) }
    }

    /// Where the shorter second row sits when the cell count is odd.
    var ringOddRow: RingOddRow {
        didSet { store.set(ringOddRow.rawValue, forKey: Keys.ringOddRow) }
    }

    /// Each inner array is one centered row in the panel.
    var ringRows: [[RingItem]] {
        didSet {
            alignRingRowIDs()
            persistRingRows()
        }
    }

    /// Stable identity for each panel row, so a line break keeps its place while it is dragged.
    var ringRowIDs: [UUID] = []

    /// iPhone, iPad, and Apple Watch rings kept in the layout. Hidden ones stay out until shown again.
    var mobileRings: [MobileRingRecord] {
        didSet { persistMobileRings() }
    }

    /// Bluetooth devices the user chose to show as rings.
    var bluetoothRingDevices: [BluetoothRingDevice] {
        didSet {
            persistBluetoothDevices()
            onBluetoothDevicesChange?()
        }
    }

    /// Commands the user added. Each one's first printed number fills a ring.
    var commandRings: [CommandRing] {
        didSet {
            persistCommandRings()
            onCommandRingsChange?()
        }
    }

    var onCommandRingsChange: (() -> Void)?

    /// How often custom rings run their command while the panel is open.
    var commandRingInterval: Double {
        didSet {
            let clamped = min(120, max(1, commandRingInterval))
            if clamped != commandRingInterval {
                commandRingInterval = clamped
                return
            }
            store.set(clamped, forKey: Keys.commandRingInterval)
        }
    }

    static let commandRingIntervalRange: ClosedRange<Double> = 1...120

    /// Custom center-icon colors for built-in rings. Missing means system ink.
    var slotIconColors: [String: RingIconRGB] {
        didSet { persistSlotIconColors() }
    }

    /// Charging-badge choices keyed by ring or Bluetooth part. Missing means on.
    var ringChargeBadges: [String: RingChargeBadgeStyle] {
        didSet { persistRingChargeBadges() }
    }

    /// One-line or two-line captions. Missing means two lines: name, then value.
    var ringCaptionLayouts: [String: RingCaptionLayout] {
        didSet { persistRingCaptionLayouts() }
    }

    /// Bolt while charging below 100%.
    var chargeBoltStyle: ChargeBoltStyle {
        didSet { store.set(chargeBoltStyle.rawValue, forKey: Keys.chargeBoltStyle) }
    }

    /// Bolt once the battery reads 100%.
    var fullChargeBoltStyle: ChargeBoltStyle {
        didSet { store.set(fullChargeBoltStyle.rawValue, forKey: Keys.fullChargeBoltStyle) }
    }

    var chargeBoltCustom: ChargeBoltCustomColors {
        didSet { persistBoltColor(chargeBoltCustom, key: Keys.chargeBoltCustom) }
    }

    var fullChargeBoltCustom: ChargeBoltCustomColors {
        didSet { persistBoltColor(fullChargeBoltCustom, key: Keys.fullChargeBoltCustom) }
    }

    /// A part with no saved bolt choice keeps the shared charging and full colors.
    func resolvedChargeBolt(for badge: RingChargeBadgeStyle) -> ResolvedChargeBolt {
        ResolvedChargeBolt(
            charging: badge.chargingStyle ?? chargeBoltStyle,
            full: badge.fullStyle ?? fullChargeBoltStyle,
            chargingCustom: badge.chargingCustom ?? chargeBoltCustom,
            fullCustom: badge.fullCustom ?? fullChargeBoltCustom
        )
    }

    private func persistBoltColor(_ color: ChargeBoltCustomColors, key: String) {
        if let data = try? JSONEncoder().encode(color) {
            store.set(data, forKey: key)
        }
    }

    private static func boltColors(_ defaults: UserDefaults, key: String, fallback: RingIconRGB) -> ChargeBoltCustomColors {
        guard let data = defaults.data(forKey: key) else {
            return ChargeBoltCustomColors(both: fallback)
        }
        if let stored = try? JSONDecoder().decode(ChargeBoltCustomColors.self, from: data) {
            return stored
        }
        if let single = try? JSONDecoder().decode(RingIconRGB.self, from: data) {
            return ChargeBoltCustomColors(both: single)
        }
        return ChargeBoltCustomColors(both: fallback)
    }

    static func chargeBadgeKey(slot: RingSlot) -> String {
        "slot:\(slot.rawValue)"
    }

    static func chargeBadgeKey(address: String, ringID: UUID, part: BluetoothBatteryPart) -> String {
        "bt:\(address):\(ringID.uuidString):\(part.rawValue)"
    }

    static func chargeBadgeKey(mobileID: String) -> String {
        "mobile:\(mobileID)"
    }

    func chargeBadgeStyle(key: String) -> RingChargeBadgeStyle {
        ringChargeBadges[key] ?? .on
    }

    func setChargeBadgeStyle(_ style: RingChargeBadgeStyle, key: String) {
        var copy = style
        copy.samplePercent = min(100, max(0, copy.samplePercent))
        ringChargeBadges[key] = copy
    }

    static func captionLayoutKey(slot: RingSlot) -> String {
        "slot:\(slot.rawValue)"
    }

    static func captionLayoutKey(mobileID: String) -> String {
        "mobile:\(mobileID)"
    }

    static func captionLayoutKey(ringID: UUID) -> String {
        "ring:\(ringID.uuidString)"
    }

    static func captionLayoutKey(commandID: UUID) -> String {
        "command:\(commandID.uuidString)"
    }

    func captionLayout(key: String) -> RingCaptionLayout {
        ringCaptionLayouts[key] ?? .stacked
    }

    func setCaptionLayout(_ layout: RingCaptionLayout, key: String) {
        if layout == .stacked {
            guard ringCaptionLayouts[key] != nil else { return }
            ringCaptionLayouts.removeValue(forKey: key)
        } else {
            ringCaptionLayouts[key] = layout
        }
    }

    /// Every ring and speed slot, in the order shown in settings. Enabled ones
    /// keep this order in the popover.
    var ringCatalog: [RingSlot] {
        didSet {
            let unique = Self.uniqueSlots(ringCatalog)
            if unique != ringCatalog {
                ringCatalog = unique
                return
            }
            store.set(unique.map(\.rawValue), forKey: Keys.ringCatalog)
            storeVisibleRings()
        }
    }

    var enabledRingSlots: Set<RingSlot> {
        didSet { storeVisibleRings() }
    }

    /// Enabled slots in popover order.
    var ringOrder: [RingSlot] {
        ringCatalog.filter { enabledRingSlots.contains($0) }
    }

    func setRingSlot(_ slot: RingSlot, visible: Bool) {
        if visible {
            // A ring that was never placed gets its spot first: once it counts as shown,
            // the layout no longer reserves a place for it.
            let needsPlacement = !ringRows.flatMap({ $0 }).contains(where: { $0.slot == slot })
            let placed = needsPlacement ? ringLayoutEntries() : []
            enabledRingSlots.insert(slot)
            if needsPlacement {
                applyRingLayout(placed)
            }
        } else {
            enabledRingSlots.remove(slot)
        }
    }

    /// One list for settings: placed rings in panel order, with a line break between rows and hidden built-in rings kept in their catalog spot.
    func ringLayoutEntries() -> [RingLayoutEntry] {
        var entries: [RingLayoutEntry] = []
        for (rowIndex, row) in ringRows.enumerated() {
            if rowIndex > 0 {
                let id = rowIndex < ringRowIDs.count ? ringRowIDs[rowIndex] : UUID()
                entries.append(RingLayoutEntry(kind: .lineBreak(id)))
            }
            for item in row {
                if let slot = item.slot {
                    entries.append(RingLayoutEntry(kind: .slot(slot)))
                } else if let address = item.address, let ringID = item.ringID {
                    entries.append(RingLayoutEntry(kind: .bluetooth(address: address, ringID: ringID)))
                }
            }
        }
        let placedSlots = Set(entries.compactMap { entry -> RingSlot? in
            if case .slot(let slot) = entry.kind { return slot }
            return nil
        })
        for slot in ringCatalog where !enabledRingSlots.contains(slot) && !placedSlots.contains(slot) {
            let earlier = ringCatalog.prefix { $0 != slot }.reversed().first { placedSlots.contains($0) }
            if let earlier,
               let index = entries.firstIndex(where: { if case .slot(let item) = $0.kind { return item == earlier } else { return false } }) {
                entries.insert(RingLayoutEntry(kind: .slot(slot)), at: entries.index(after: index))
            } else {
                entries.insert(RingLayoutEntry(kind: .slot(slot)), at: 0)
            }
        }
        return entries
    }

    func addLineBreak() {
        var entries = ringLayoutEntries()
        if case .lineBreak = entries.last?.kind { return }
        entries.append(RingLayoutEntry(kind: .lineBreak(UUID())))
        applyRingLayout(entries)
    }

    func removeLineBreak(_ id: String) {
        var entries = ringLayoutEntries()
        entries.removeAll { $0.id == id }
        applyRingLayout(entries)
    }

    func moveRingLayoutEntry(id: String, to targetID: String) {
        guard id != targetID else { return }
        var entries = ringLayoutEntries()
        guard let from = entries.firstIndex(where: { $0.id == id }),
              let target = entries.firstIndex(where: { $0.id == targetID })
        else { return }
        let entry = entries.remove(at: from)
        let insertAt = target > from ? target : target
        entries.insert(entry, at: min(insertAt, entries.count))
        applyRingLayout(entries)
    }

    private func applyRingLayout(_ entries: [RingLayoutEntry]) {
        var seenSlots = Set<RingSlot>()
        var slots: [RingSlot] = []
        var rows: [[RingItem]] = [[]]
        var ids: [UUID] = [ringRowIDs.first ?? UUID()]
        for entry in entries {
            switch entry.kind {
            case .lineBreak(let id):
                guard rows[rows.count - 1].isEmpty == false else { continue }
                rows.append([])
                ids.append(id)
            case .slot(let slot):
                if seenSlots.insert(slot).inserted {
                    slots.append(slot)
                }
                rows[rows.count - 1].append(.slot(slot))
            case .bluetooth(let address, let ringID):
                rows[rows.count - 1].append(.bluetooth(address: address, ringID: ringID))
            }
        }
        let keepTrailingRow = entries.last.map { if case .lineBreak = $0.kind { return true } else { return false } } ?? false
        if rows.last?.isEmpty == true, rows.count > 1, !keepTrailingRow {
            rows.removeLast()
            ids.removeLast()
        }
        for slot in RingSlot.allCases where seenSlots.insert(slot).inserted {
            slots.append(slot)
        }
        ringRowIDs = ids
        ringRows = rows
        ringCatalog = slots
    }

    func displayedRingRows(seen: [BluetoothSeenDevice], mobile: [MobileBatteryDevice] = []) -> [[RingItem]] {
        let shown = ringRows.map { row in
            row.filter { item in
                guard let slot = item.slot else { return true }
                return enabledRingSlots.contains(slot)
            }
        }
        let visible = RingBoard.visibleRows(rows: shown, devices: bluetoothRingDevices, seen: seen)
        let connected = Set(mobile.map(\.id))
        let hidden = Set(mobileRings.filter(\.hidden).map(\.id))
        let placed = visible.compactMap { row -> [RingItem]? in
            let kept = row.filter { item in
                guard let id = item.mobileID else { return true }
                return connected.contains(id)
            }
            return kept.isEmpty ? nil : kept
        }
        return MobileBatteryBoard.appending(mobile, to: placed, except: hidden)
    }

    private func alignRingRowIDs() {
        guard ringRowIDs.count != ringRows.count else { return }
        var ids = ringRowIDs
        if ids.count < ringRows.count {
            ids.append(contentsOf: (0..<(ringRows.count - ids.count)).map { _ in UUID() })
        } else {
            ids = Array(ids.prefix(ringRows.count))
        }
        ringRowIDs = ids
    }

    func moveRingItem(id: String, to targetID: String) {
        guard id != targetID,
              let from = ringItemPosition(id),
              let target = ringItemPosition(targetID)
        else { return }
        if from.row == target.row {
            var items = ringRows[from.row]
            let destination = target.index > from.index ? target.index + 1 : target.index
            items.move(fromOffsets: IndexSet(integer: from.index), toOffset: destination)
            ringRows[from.row] = items
            return
        }
        var rows = ringRows
        let item = rows[from.row].remove(at: from.index)
        var row = target.row
        if rows[from.row].isEmpty, rows.count > 1 {
            rows.remove(at: from.row)
            if from.row < row { row -= 1 }
        }
        let index = min(max(target.index, 0), rows[row].count)
        rows[row].insert(item, at: index)
        ringRows = rows
    }

    func moveRingItem(id: String, toEndOfRow row: Int) {
        guard ringRows.indices.contains(row), let from = ringItemPosition(id) else { return }
        if from.row == row, from.index == ringRows[row].count - 1 { return }
        var rows = ringRows
        let item = rows[from.row].remove(at: from.index)
        var destination = row
        if rows[from.row].isEmpty, from.row != row, rows.count > 1 {
            rows.remove(at: from.row)
            if from.row < destination { destination -= 1 }
        }
        guard rows.indices.contains(destination) else { return }
        rows[destination].append(item)
        ringRows = rows
    }

    private func ringItemPosition(_ id: String) -> (row: Int, index: Int)? {
        for (row, items) in ringRows.enumerated() {
            if let index = items.firstIndex(where: { $0.id == id }) {
                return (row, index)
            }
        }
        return nil
    }

    func moveRingItemLeft(row: Int, index: Int) {
        guard ringRows.indices.contains(row), ringRows[row].indices.contains(index), index > 0 else { return }
        ringRows[row].swapAt(index, index - 1)
    }

    func moveRingItemRight(row: Int, index: Int) {
        guard ringRows.indices.contains(row), ringRows[row].indices.contains(index), index + 1 < ringRows[row].count else { return }
        ringRows[row].swapAt(index, index + 1)
    }

    func moveRingItemToRow(fromRow: Int, index: Int, toRow: Int) {
        guard ringRows.indices.contains(fromRow), ringRows.indices.contains(toRow), fromRow != toRow else { return }
        guard ringRows[fromRow].indices.contains(index) else { return }
        let item = ringRows[fromRow].remove(at: index)
        ringRows[toRow].append(item)
        ringRows = occupiedRows(ringRows)
    }

    func addRingRow() {
        ringRows.append([])
    }

    func removeRingRow(_ index: Int) {
        guard ringRows.indices.contains(index), ringRows.count > 1 else { return }
        let items = ringRows.remove(at: index)
        let destination = min(index, ringRows.count - 1)
        ringRows[destination].append(contentsOf: items)
        ringRows = occupiedRows(ringRows)
    }

    func adoptMobileDevices(_ devices: [MobileBatteryDevice]) {
        var records = mobileRings
        var changed = false
        var appended: [String] = []
        let placed = Set(ringRows.flatMap { $0.compactMap(\.mobileID) })
        for device in devices {
            if let index = records.firstIndex(where: { $0.id == device.id }) {
                if records[index].name != device.name || records[index].kind != device.kind {
                    records[index].name = device.name
                    records[index].kind = device.kind
                    changed = true
                }
                if records[index].hidden || placed.contains(device.id) { continue }
                appended.append(device.id)
            } else {
                records.append(MobileRingRecord(
                    id: device.id,
                    name: device.name,
                    kind: device.kind,
                    colorID: nil,
                    hidden: false
                ))
                changed = true
                appended.append(device.id)
            }
        }
        if changed { mobileRings = records }
        guard !appended.isEmpty else { return }
        if ringRows.isEmpty { ringRows = [[]] }
        for id in appended {
            ringRows[ringRows.count - 1].append(.mobile(id))
        }
    }

    func removeMobileRing(id: String) {
        if let index = mobileRings.firstIndex(where: { $0.id == id }) {
            mobileRings[index].hidden = true
        }
        ringRows = occupiedRows(ringRows.map { row in
            row.filter { $0.mobileID != id }
        })
    }

    func showMobileRing(id: String, inRow row: Int?) {
        guard let index = mobileRings.firstIndex(where: { $0.id == id }) else { return }
        mobileRings[index].hidden = false
        let placed = ringRows.flatMap { $0 }.contains { $0.mobileID == id }
        if !placed {
            if row == nil {
                addRingRow()
                ringRows[ringRows.count - 1].append(.mobile(id))
                return
            }
            if ringRows.isEmpty { ringRows = [[]] }
            let destination = ringRows.indices.contains(row!) ? row! : ringRows.count - 1
            ringRows[destination].append(.mobile(id))
            return
        }
        if let row {
            moveRingItem(id: RingItem.mobile(id).id, toEndOfRow: row)
        }
    }

    func setMobileDisplayName(id: String, name: String) {
        guard let index = mobileRings.firstIndex(where: { $0.id == id }) else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        mobileRings[index].customName = trimmed.isEmpty ? nil : trimmed
    }

    func assignMobileRingColor(id: String, colorID: UUID) {
        guard let index = mobileRings.firstIndex(where: { $0.id == id }) else { return }
        mobileRings[index].colorID = colorID
    }

    func addBluetoothDevice(_ incoming: BluetoothSeenDevice) {
        var seen = incoming
        seen.address = BluetoothBatteryReader.normalizeAddress(incoming.address)
        guard !bluetoothRingDevices.contains(where: {
            BluetoothBatteryReader.normalizeAddress($0.address) == seen.address
        }) else { return }
        let parts = BluetoothBatteryPart.ordered(Array(seen.reportedParts))
        let multi = seen.isMulti
        let model = seen.model
        let rings = (parts.isEmpty ? [BluetoothBatteryPart.single] : parts).map {
            BluetoothDisplayRing.make(parts: [$0], model: model)
        }
        bluetoothRingDevices.append(
            BluetoothRingDevice(
                address: seen.address,
                name: seen.name,
                multi: multi,
                rings: rings,
                productID: seen.productID,
                minorType: seen.minorType,
                vendorID: seen.vendorID
            )
        )
        appendBluetoothItems(address: seen.address, ringIDs: rings.map(\.id))
    }

    func removeBluetoothDevice(address: String) {
        bluetoothRingDevices.removeAll { $0.address == address }
        ringRows = occupiedRows(ringRows.map { row in
            row.filter { $0.address != address }
        })
    }

    func setBluetoothRingDisconnected(address: String, ringID: UUID, style: BluetoothDisconnectedStyle) {
        updateBluetoothRing(address: address, ringID: ringID) { $0.whenDisconnected = style }
    }

    func setBluetoothRingIncomplete(address: String, ringID: UUID, style: BluetoothIncompleteStyle) {
        updateBluetoothRing(address: address, ringID: ringID) { $0.whenIncomplete = style }
    }

    func setBluetoothRingGlyph(address: String, ringID: UUID, part: BluetoothBatteryPart?, glyph: GlyphSlot) {
        guard let device = bluetoothRingDevices.first(where: { $0.address == address }) else { return }
        let model = device.model
        updateBluetoothRing(address: address, ringID: ringID) { ring in
            if ring.automaticIcons {
                ring.glyph = HeadphoneSymbols.glyph(model: model, parts: ring.parts)
                if ring.parts.count == 2 {
                    for side in ring.parts {
                        ring.sideGlyphs[side] = HeadphoneSymbols.glyph(model: model, part: side)
                    }
                }
                ring.automaticIcons = false
            }
            if let part {
                ring.sideGlyphs[part] = glyph
            } else {
                ring.glyph = glyph
            }
        }
    }

    func setBluetoothRingIconColor(address: String, ringID: UUID, part: BluetoothBatteryPart?, color: RingIconRGB?) {
        updateBluetoothRing(address: address, ringID: ringID) { ring in
            if let part {
                if let color {
                    ring.sideColors[part] = color
                } else {
                    ring.sideColors.removeValue(forKey: part)
                }
            } else {
                ring.iconColor = color
            }
        }
    }

    func setBluetoothRingPart(address: String, ringID: UUID, part: BluetoothBatteryPart, included: Bool) {
        guard let index = bluetoothRingDevices.firstIndex(where: { $0.address == address }) else { return }
        var device = bluetoothRingDevices[index]
        guard let ringIndex = device.rings.firstIndex(where: { $0.id == ringID }) else { return }
        if included {
            for other in device.rings.indices where other != ringIndex {
                device.rings[other].parts.removeAll { $0 == part }
            }
            if !device.rings[ringIndex].parts.contains(part) {
                device.rings[ringIndex].parts.append(part)
            }
        } else {
            device.rings[ringIndex].parts.removeAll { $0 == part }
        }
        device.rings[ringIndex].parts = BluetoothBatteryPart.ordered(device.rings[ringIndex].parts)
        device.rings[ringIndex].applyAutomaticIcons(model: device.model)
        let removed = device.rings.filter { $0.parts.isEmpty }.map(\.id)
        device.rings.removeAll { $0.parts.isEmpty }
        bluetoothRingDevices[index] = device
        if !removed.isEmpty {
            ringRows = occupiedRows(ringRows.map { row in
                row.filter { item in
                    guard item.address == address, let id = item.ringID else { return true }
                    return !removed.contains(id)
                }
            })
        }
    }

    func addBluetoothDisplayRing(address: String) {
        guard let index = bluetoothRingDevices.firstIndex(where: { $0.address == address }) else { return }
        var device = bluetoothRingDevices[index]
        guard device.rings.count < 3 else { return }
        let used = Set(device.rings.flatMap(\.parts))
        let catalog: [BluetoothBatteryPart] = device.multi ? [.left, .right, .box] : [.single]
        guard let part = catalog.first(where: { !used.contains($0) }) else { return }
        let ring = BluetoothDisplayRing.make(parts: [part], model: device.model)
        device.rings.append(ring)
        bluetoothRingDevices[index] = device
        appendBluetoothItems(address: address, ringIDs: [ring.id])
    }

    func assignBluetoothRingColor(address: String, ringID: UUID, colorID: UUID) {
        updateBluetoothRing(address: address, ringID: ringID) { ring in
            ring.colorID = colorID
        }
    }

    func assignBluetoothPartColor(address: String, ringID: UUID, part: BluetoothBatteryPart, colorID: UUID) {
        updateBluetoothRing(address: address, ringID: ringID) { ring in
            ring.partColorIDs[part] = colorID
        }
    }

    func setBluetoothDisplayName(address: String, name: String) {
        guard let index = bluetoothRingDevices.firstIndex(where: { $0.address == address }) else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        bluetoothRingDevices[index].customName = trimmed.isEmpty ? nil : trimmed
    }

    func removeBluetoothDisplayRing(address: String, ringID: UUID) {
        guard let index = bluetoothRingDevices.firstIndex(where: { $0.address == address }) else { return }
        bluetoothRingDevices[index].rings.removeAll { $0.id == ringID }
        ringRows = occupiedRows(ringRows.map { row in
            row.filter { !($0.address == address && $0.ringID == ringID) }
        })
    }

    func setSlotIconColor(_ slot: RingSlot, color: RingIconRGB?) {
        if let color {
            slotIconColors[slot.rawValue] = color
        } else {
            slotIconColors.removeValue(forKey: slot.rawValue)
        }
    }

    private func updateBluetoothRing(
        address: String,
        ringID: UUID,
        _ change: (inout BluetoothDisplayRing) -> Void
    ) {
        guard let index = bluetoothRingDevices.firstIndex(where: { $0.address == address }),
              let ringIndex = bluetoothRingDevices[index].rings.firstIndex(where: { $0.id == ringID })
        else { return }
        change(&bluetoothRingDevices[index].rings[ringIndex])
    }

    private func appendBluetoothItems(address: String, ringIDs: [UUID]) {
        if ringRows.isEmpty { ringRows = [[]] }
        for id in ringIDs {
            ringRows[ringRows.count - 1].append(.bluetooth(address: address, ringID: id))
        }
    }

    func refreshBluetoothNames(from seen: [BluetoothSeenDevice]) {
        var devices = bluetoothRingDevices
        var changed = false
        for reading in seen {
            guard let index = devices.firstIndex(where: { $0.address == reading.address }) else { continue }
            if devices[index].name != reading.name {
                devices[index].name = reading.name
                changed = true
            }
            if devices[index].productID != reading.productID {
                devices[index].productID = reading.productID
                changed = true
            }
            if devices[index].minorType != reading.minorType {
                devices[index].minorType = reading.minorType
                changed = true
            }
            if devices[index].vendorID != reading.vendorID {
                devices[index].vendorID = reading.vendorID
                changed = true
            }
            for ringIndex in devices[index].rings.indices where devices[index].rings[ringIndex].automaticIcons {
                var ring = devices[index].rings[ringIndex]
                let before = ring
                ring.applyAutomaticIcons(model: reading.model)
                if ring != before {
                    devices[index].rings[ringIndex] = ring
                    changed = true
                }
            }
        }
        if changed { bluetoothRingDevices = devices }
    }

    private func occupiedRows(_ rows: [[RingItem]]) -> [[RingItem]] {
        let kept = rows.filter { !$0.isEmpty }
        guard !kept.isEmpty else { return [[]] }
        if rows.last?.isEmpty == true {
            return kept + [[]]
        }
        return kept
    }

    private func persistRingRows() {
        guard let data = try? JSONEncoder().encode(ringRows) else { return }
        store.set(data, forKey: Keys.ringRows)
    }

    private func persistMobileRings() {
        guard let data = try? JSONEncoder().encode(mobileRings) else { return }
        store.set(data, forKey: Keys.mobileRings)
    }

    private func persistBluetoothDevices() {
        guard let data = try? JSONEncoder().encode(bluetoothRingDevices) else { return }
        store.set(data, forKey: Keys.bluetoothRingDevices)
    }

    func addCommandRing(_ ring: CommandRing) {
        commandRings.append(ring)
        if ringRows.isEmpty { ringRows = [[]] }
        ringRows[ringRows.count - 1].append(.command(ring.id))
    }

    func removeCommandRing(id: UUID) {
        commandRings.removeAll { $0.id == id }
        ringRows = occupiedRows(ringRows.map { row in
            row.filter { $0.commandID != id }
        })
    }

    private func persistCommandRings() {
        guard let data = try? JSONEncoder().encode(commandRings) else { return }
        store.set(data, forKey: Keys.commandRings)
    }

    private func persistSlotIconColors() {
        guard let data = try? JSONEncoder().encode(slotIconColors) else { return }
        store.set(data, forKey: Keys.slotIconColors)
    }

    private func persistRingChargeBadges() {
        guard let data = try? JSONEncoder().encode(ringChargeBadges) else { return }
        store.set(data, forKey: Keys.ringChargeBadges)
    }

    private func persistRingCaptionLayouts() {
        guard let data = try? JSONEncoder().encode(ringCaptionLayouts) else { return }
        store.set(data, forKey: Keys.ringCaptionLayouts)
    }

    func moveRingCatalogItem(_ slot: RingSlot, to target: RingSlot) {
        guard slot != target,
              let from = ringCatalog.firstIndex(of: slot),
              let destination = ringCatalog.firstIndex(of: target)
        else { return }
        var items = ringCatalog
        items.move(fromOffsets: IndexSet(integer: from), toOffset: destination > from ? destination + 1 : destination)
        ringCatalog = items
    }

    private func storeVisibleRings() {
        store.set(ringOrder.map(\.rawValue), forKey: Keys.visibleRings)
        store.set(true, forKey: Keys.ringOrderMigrated)
    }

    private static func uniqueSlots(_ slots: [RingSlot]) -> [RingSlot] {
        var seen = Set<RingSlot>()
        var unique = slots.filter { seen.insert($0).inserted }
        for slot in RingSlot.allCases where !seen.contains(slot) {
            unique.append(slot)
        }
        return unique
    }

    var showEnergyFlow: Bool {
        didSet { commitPopoverVisibility(.flow, key: Keys.showEnergyFlow) }
    }

    var showTopApps: Bool {
        didSet {
            commitPopoverVisibility(.topApps, key: Keys.showTopApps) {
                self.onTopAppSamplingChange?()
            }
        }
    }

    var showLowPower: Bool {
        didSet { commitPopoverVisibility(.lowPower, key: Keys.showLowPower) }
    }

    var showBatteryCycle: Bool {
        didSet { commitPopoverVisibility(.batteryCycle, key: Keys.showBatteryCycle) }
    }

    /// Percent, milliamp-hour ratio, or both, for the cycle block's capacity line.
    var batteryCapacityStyle: BatteryCapacityStyle {
        didSet { store.set(batteryCapacityStyle.rawValue, forKey: Keys.batteryCapacityStyle) }
    }

    /// Saved plug-in / battery policy. Nil until the user sets it or overrides the current mode.
    var lowPowerStrategy: LowPowerPreset? {
        didSet {
            if let lowPowerStrategy {
                store.set(lowPowerStrategy.rawValue, forKey: Keys.lowPowerStrategy)
            } else {
                store.removeObject(forKey: Keys.lowPowerStrategy)
            }
        }
    }

    /// Side by side when the labels fit, or always one button per row.
    var lowPowerButtonLayout: LowPowerButtonLayout {
        didSet { store.set(lowPowerButtonLayout.rawValue, forKey: Keys.lowPowerButtonLayout) }
    }

    /// Both energy-mode buttons, or exactly one of them.
    var lowPowerButtonVisibility: LowPowerButtonVisibility {
        didSet { store.set(lowPowerButtonVisibility.rawValue, forKey: Keys.lowPowerButtonVisibility) }
    }

    /// Blue, the system low-power yellow, or a picked color, while the mode is on.
    var lowPowerButtonColor: LowPowerButtonColor {
        didSet { store.set(lowPowerButtonColor.rawValue, forKey: Keys.lowPowerButtonColor) }
    }

    /// Icon circle only, or the whole button with a pale surround.
    var lowPowerButtonTintExtent: LowPowerButtonTintExtent {
        didSet { store.set(lowPowerButtonTintExtent.rawValue, forKey: Keys.lowPowerButtonTintExtent) }
    }

    var lowPowerButtonCustomColor: RingIconRGB {
        didSet {
            if let data = try? JSONEncoder().encode(lowPowerButtonCustomColor) {
                store.set(data, forKey: Keys.lowPowerButtonCustomColor)
            }
        }
    }

    var showLocalIP: Bool {
        didSet {
            commitPopoverVisibility(.localIP, key: Keys.showLocalIP) {
                self.onLocalIPChange?()
            }
        }
    }

    /// Which address kinds the IP block lists. More than one can be on.
    var ipScopes: Set<IPAddressScope> {
        didSet {
            store.set(ipScopes.map(\.rawValue).sorted(), forKey: Keys.ipScopes)
            onLocalIPChange?()
        }
    }

    var ipFamilies: Set<IPAddressFamily> {
        didSet {
            store.set(ipFamilies.map(\.rawValue).sorted(), forKey: Keys.ipFamilies)
            onLocalIPChange?()
        }
    }

    var popoverOrder: [PopoverEntry] {
        didSet { store.set(popoverOrder.map(\.rawValue), forKey: Keys.popoverOrder) }
    }

    var topAppWindowMinutes: Int {
        didSet { storeClamped(\.topAppWindowMinutes, range: Self.topAppWindowRange, key: Keys.topAppWindowMinutes) }
    }

    var topAppIntervalSeconds: Int {
        didSet { storeClamped(\.topAppIntervalSeconds, range: Self.topAppIntervalRange, key: Keys.topAppIntervalSeconds) }
    }

    var topAppLimit: Int {
        didSet { storeClamped(\.topAppLimit, range: Self.topAppLimitRange, key: Keys.topAppLimit) }
    }

    /// List, horizontal bars, or vertical columns for the energy-impact block.
    var topAppsChart: TopAppsChartStyle {
        didSet { store.set(topAppsChart.rawValue, forKey: Keys.topAppsChart) }
    }

    /// Download rate that fills the ring to 50%.
    var downloadHalfKilobytes: Int {
        didSet { storeRingScale(\.downloadHalfKilobytes, range: Self.halfSpeedRange, key: Keys.downloadHalfKilobytes) }
    }

    /// Upload rate that fills the ring to 50%.
    var uploadHalfKilobytes: Int {
        didSet { storeRingScale(\.uploadHalfKilobytes, range: Self.halfSpeedRange, key: Keys.uploadHalfKilobytes) }
    }

    /// Battery temperature that fills the ring to 50%. Stored in Celsius.
    var temperatureHalfCelsius: Int {
        didSet { storeRingScale(\.temperatureHalfCelsius, range: Self.temperatureHalfRange, key: Keys.temperatureHalfCelsius) }
    }

    /// Celsius or Fahrenheit for the battery-temperature caption and its 50% mark.
    var temperatureUnit: TemperatureUnit {
        didSet { store.set(temperatureUnit.rawValue, forKey: Keys.temperatureUnit) }
    }

    /// Swap used that fills the ring to 50%. A full ring stays one memory of swap.
    var swapHalfMegabytes: Int {
        didSet { storeRingScale(\.swapHalfMegabytes, range: Self.swapHalfLimit(), key: Keys.swapHalfMegabytes) }
    }

    /// Compressor RAM that fills the ring to 50%. A full ring stays one memory.
    var compressorHalfMegabytes: Int {
        didSet { storeRingScale(\.compressorHalfMegabytes, range: Self.swapHalfLimit(), key: Keys.compressorHalfMegabytes) }
    }

    /// Disk swap plus compressor that fills the overflow ring to 50%.
    var overflowHalfMegabytes: Int {
        didSet { storeRingScale(\.overflowHalfMegabytes, range: Self.swapHalfLimit(), key: Keys.overflowHalfMegabytes) }
    }

    var thermalNominalPercent: Int {
        didSet { storeRingScale(\.thermalNominalPercent, range: Self.thermalPercentRange, key: Keys.thermalNominalPercent) }
    }

    var thermalFairPercent: Int {
        didSet { storeRingScale(\.thermalFairPercent, range: Self.thermalPercentRange, key: Keys.thermalFairPercent) }
    }

    var thermalSeriousPercent: Int {
        didSet { storeRingScale(\.thermalSeriousPercent, range: Self.thermalPercentRange, key: Keys.thermalSeriousPercent) }
    }

    var thermalCriticalPercent: Int {
        didSet { storeRingScale(\.thermalCriticalPercent, range: Self.thermalPercentRange, key: Keys.thermalCriticalPercent) }
    }

    func movePopoverBlock(_ block: PopoverBlock, to target: PopoverBlock) {
        movePopoverEntry(.block(block), to: .block(target))
    }

    func movePopoverEntry(_ entry: PopoverEntry, to target: PopoverEntry) {
        guard entry.id != target.id,
              let from = popoverOrder.firstIndex(where: { $0.id == entry.id }),
              let destination = popoverOrder.firstIndex(where: { $0.id == target.id })
        else { return }
        var items = popoverOrder
        items.move(fromOffsets: IndexSet(integer: from), toOffset: destination > from ? destination + 1 : destination)
        popoverOrder = items
    }

    /// New lines start at the end of the order. Dragging is how they land between blocks.
    func addPopoverDivider() {
        popoverOrder.append(.divider(UUID()))
    }

    func removePopoverDivider(id: UUID) {
        guard popoverOrder.contains(where: { $0 == .divider(id) }) else { return }
        popoverOrder.removeAll { $0 == .divider(id) }
    }

    /// Lines that do not actually separate visible blocks are left out.
    /// Leading, trailing, and consecutive dividers collapse so the panel never stacks empty rules.
    var renderedPopoverEntries: [PopoverEntry] {
        var rendered: [PopoverEntry] = []
        var pendingDivider: PopoverEntry?
        var emittedVisible = false
        for entry in popoverOrder {
            switch entry {
            case .block(let block):
                guard isPopoverBlockVisible(block) else { continue }
                if emittedVisible, let pendingDivider {
                    rendered.append(pendingDivider)
                }
                pendingDivider = nil
                emittedVisible = true
                rendered.append(entry)
            case .divider:
                if emittedVisible {
                    pendingDivider = entry
                }
            }
        }
        return rendered
    }

    func isPopoverBlockVisible(_ block: PopoverBlock) -> Bool {
        switch block {
        case .rings: showStatusRings
        case .flow: showEnergyFlow
        case .topApps: showTopApps
        case .lowPower: showLowPower
        case .localIP: showLocalIP
        case .batteryCycle: showBatteryCycle
        case .settings: settingsButtonPlacement == .ownBlock && showSettingsBlock
        }
    }

    /// Hosts the settings picker may offer. Hidden blocks and the settings block are left out.
    var visibleSettingsHosts: [SettingsButtonHost] {
        popoverOrder.compactMap { entry in
            guard let block = entry.block, let host = block.settingsHost, isPopoverBlockVisible(block) else { return nil }
            return host
        }
    }

    /// True when this block is shown and it is the only one. Its toggle stays on.
    /// Dividers are not content blocks, so they never satisfy the “one block stays on” rule.
    func isSoleVisiblePopoverBlock(_ block: PopoverBlock) -> Bool {
        isPopoverBlockVisible(block) && !popoverOrder.contains { entry in
            guard let other = entry.block, other != block else { return false }
            return isPopoverBlockVisible(other)
        }
    }

    private func commitPopoverVisibility(_ block: PopoverBlock, key: String, sideEffect: (() -> Void)? = nil) {
        if !isPopoverBlockVisible(block), !popoverOrder.contains(where: { entry in
            guard let other = entry.block else { return false }
            return isPopoverBlockVisible(other)
        }) {
            revealPopoverBlock(block)
            return
        }
        store.set(isPopoverBlockVisible(block), forKey: key)
        sideEffect?()
        keepSettingsButtonOffHiddenHost()
    }

    /// Stored panels with every block off come back with the first block in order (rings if the order is empty).
    private func ensureOnePopoverBlockVisible() {
        if popoverOrder.contains(where: { entry in
            guard let block = entry.block else { return false }
            return isPopoverBlockVisible(block)
        }) { return }
        let target = popoverOrder.compactMap(\.block).first ?? .rings
        revealPopoverBlock(target)
        store.set(true, forKey: visibilityKey(for: target))
    }

    private func visibilityKey(for block: PopoverBlock) -> String {
        switch block {
        case .rings: Keys.showStatusRings
        case .flow: Keys.showEnergyFlow
        case .topApps: Keys.showTopApps
        case .lowPower: Keys.showLowPower
        case .localIP: Keys.showLocalIP
        case .batteryCycle: Keys.showBatteryCycle
        case .settings: Keys.showSettingsBlock
        }
    }

    private func revealPopoverBlock(_ block: PopoverBlock) {
        switch block {
        case .rings: showStatusRings = true
        case .flow: showEnergyFlow = true
        case .topApps: showTopApps = true
        case .lowPower: showLowPower = true
        case .localIP: showLocalIP = true
        case .batteryCycle: showBatteryCycle = true
        case .settings: showSettingsBlock = true
        }
    }

    /// A hidden host does not keep the button. Move forward through the panel order, then wrap once.
    private func keepSettingsButtonOffHiddenHost() {
        guard settingsButtonPlacement == .insideBlock else { return }
        guard !isPopoverBlockVisible(settingsButtonHost.popoverBlock) else { return }
        if let next = SettingsButtonHost.nextVisible(
            after: settingsButtonHost,
            order: popoverOrder.compactMap(\.block),
            isVisible: isPopoverBlockVisible
        ) {
            settingsButtonHost = next
        } else {
            settingsButtonPlacement = .ownBlock
            if !showSettingsBlock {
                showSettingsBlock = true
            }
        }
    }

    private func storeRingScale(_ keyPath: ReferenceWritableKeyPath<AppSettings, Int>, range: ClosedRange<Int>, key: String) {
        let clamped = min(range.upperBound, max(range.lowerBound, self[keyPath: keyPath]))
        if clamped != self[keyPath: keyPath] {
            self[keyPath: keyPath] = clamped
            return
        }
        store.set(clamped, forKey: key)
    }

    private func storeClamped(_ keyPath: ReferenceWritableKeyPath<AppSettings, Int>, range: ClosedRange<Int>, key: String) {
        let clamped = min(range.upperBound, max(range.lowerBound, self[keyPath: keyPath]))
        if clamped != self[keyPath: keyPath] {
            self[keyPath: keyPath] = clamped
            return
        }
        store.set(clamped, forKey: key)
        onTopAppSamplingChange?()
    }

    /// Built-in order: one divider between each pair of blocks. Hidden blocks collapse
    /// those lines, so the panel shows a single line between blocks that are on.
    static func defaultPopoverOrder() -> [PopoverEntry] {
        PopoverBlock.allCases.enumerated().flatMap { index, block in
            index == 0 ? [PopoverEntry.block(block)] : [.divider(UUID()), .block(block)]
        }
    }

    /// Block sequence saved before dividers were part of the built-in default.
    static let previousDefaultPopoverOrder: [String] = PopoverBlock.allCases.map(\.rawValue)

    private static func restoredPopoverOrder(from defaults: UserDefaults) -> [PopoverEntry] {
        let stored = defaults.stringArray(forKey: Keys.popoverOrder) ?? []
        if stored.isEmpty {
            return defaultPopoverOrder()
        }
        var seenBlocks = Set<PopoverBlock>()
        var seenDividers = Set<UUID>()
        var order: [PopoverEntry] = []
        for raw in stored {
            guard let entry = PopoverEntry(rawValue: raw) else { continue }
            switch entry {
            case .block(let block):
                guard seenBlocks.insert(block).inserted else { continue }
                order.append(entry)
            case .divider(let id):
                guard seenDividers.insert(id).inserted else { continue }
                order.append(entry)
            }
        }
        for block in PopoverBlock.allCases where !seenBlocks.contains(block) {
            order.append(.block(block))
        }
        return order
    }

    /// 50% can move, but it has to stay below one full memory so the top of the ring can remain there.
    static func swapHalfLimit() -> ClosedRange<Int> {
        let memoryMB = Int((SwapUsageFormat.physicalMemoryBytes() / 1_048_576).rounded(.down))
        let capped = memoryMB > swapHalfStep ? memoryMB - swapHalfStep : swapHalfRange.upperBound
        let upper = min(swapHalfRange.upperBound, max(swapHalfRange.lowerBound, capped))
        return swapHalfRange.lowerBound...upper
    }

    /// Megabytes that fill the swap ring to 50% when the user has not chosen one.
    /// That default is a quarter of installed memory, snapped to the stepper step.
    static func defaultSwapHalfMegabytes() -> Int {
        let quarter = SwapUsageFormat.physicalMemoryBytes() / 4
        let megabytes = Int((quarter / 1_048_576).rounded())
        let limit = swapHalfLimit()
        let step = swapHalfStep
        let snapped = ((max(megabytes, 0) + step / 2) / step) * step
        let resolved = snapped == 0 ? limit.lowerBound : snapped
        return min(limit.upperBound, max(limit.lowerBound, resolved))
    }

    private static func clampedStoredInteger(
        _ defaults: UserDefaults,
        key: String,
        fallback: Int,
        range: ClosedRange<Int>
    ) -> Int {
        guard defaults.object(forKey: key) != nil else { return fallback }
        return min(range.upperBound, max(range.lowerBound, defaults.integer(forKey: key)))
    }

    /// Right-click unless the user picks another placement. Unknown stored values stay on the right-click menu.
    var settingsButtonPlacement: SettingsButtonPlacement {
        didSet {
            store.set(settingsButtonPlacement.rawValue, forKey: Keys.settingsButtonPlacement)
            if settingsButtonPlacement == .insideBlock {
                keepSettingsButtonOffHiddenHost()
            }
            if settingsButtonPlacement != .ownBlock {
                ensureOnePopoverBlockVisible()
            }
        }
    }

    /// Host block used when the button sits inside an existing block.
    var settingsButtonHost: SettingsButtonHost {
        didSet { store.set(settingsButtonHost.rawValue, forKey: Keys.settingsButtonHost) }
    }

    /// Show or hide the standalone settings block in the panel list.
    var showSettingsBlock: Bool {
        didSet { commitPopoverVisibility(.settings, key: Keys.showSettingsBlock) }
    }

    var automaticallyCheckForUpdates: Bool {
        didSet { store.set(automaticallyCheckForUpdates, forKey: Keys.automaticallyCheckForUpdates) }
    }

    var language: AppLanguage {
        didSet {
            store.set(language.rawValue, forKey: Keys.language)
            clearLegacyAppleLanguages()
        }
    }

    var resolvedLocale: Locale { language.resolvedLocale }

    init(defaults: UserDefaults = .standard) {
        store = defaults
        let iconRaw = defaults.string(forKey: Keys.iconStyle) ?? MenuBarIconStyle.systemPercentInside.rawValue
        let legacyStyle = MenuBarIconStyle(rawValue: iconRaw) ?? .systemPercentInside
        let outlined: Bool
        if defaults.object(forKey: Keys.iconOutlined) == nil {
            outlined = legacyStyle.isOutlined
        } else {
            outlined = defaults.bool(forKey: Keys.iconOutlined)
        }
        let digits: MenuBarDigitPlacement
        if let storedDigits = defaults.string(forKey: Keys.digitPlacement),
           let parsed = MenuBarDigitPlacement(rawValue: storedDigits) {
            digits = parsed
        } else {
            digits = legacyStyle.digits
        }
        iconOutlined = outlined
        digitPlacement = digits

        let paletteRaw = defaults.string(forKey: Keys.palette) ?? ThemePalette.semantic.rawValue
        let resolvedPalette = ThemePalette(rawValue: paletteRaw) ?? .semantic
        palette = resolvedPalette

        if let data = defaults.data(forKey: Keys.ringTint),
           let decoded = try? JSONDecoder().decode(RingTintSettings.self, from: data) {
            ringTint = decoded.withRoundedDefaultStops()
        } else {
            ringTint = .preset(.system)
        }
        if let data = defaults.data(forKey: Keys.flowTint),
           let decoded = try? JSONDecoder().decode(FlowTintSettings.self, from: data) {
            flowTint = decoded
        } else {
            flowTint = .preset(.system)
        }

        if let data = defaults.data(forKey: Keys.ringIcons),
           let decoded = try? JSONDecoder().decode(RingIconSettings.self, from: data) {
            ringIcons = decoded
        } else {
            ringIcons = .classic
        }
        if let data = defaults.data(forKey: Keys.flowIcons),
           let decoded = try? JSONDecoder().decode(FlowIconSettings.self, from: data) {
            flowIcons = decoded
        } else {
            flowIcons = .classic
        }

        let tint: MenuBarTintScheme
        if let data = defaults.data(forKey: Keys.menuBarTint),
           let scheme = try? JSONDecoder().decode(MenuBarTintScheme.self, from: data) {
            tint = scheme.normalized()
        } else if defaults.object(forKey: Keys.lowBatteryTintEnabled) != nil,
                  defaults.bool(forKey: Keys.lowBatteryTintEnabled) == false {
            tint = .off
        } else {
            tint = .systemDefault
        }
        menuBarTint = tint
        menuBarLowPowerIcon = MenuBarLowPowerIconMode(rawValue: defaults.string(forKey: Keys.menuBarLowPowerIcon) ?? "") ?? .lowPowerColor
        let storedShare = defaults.object(forKey: Keys.menuBarLowPowerShare) == nil ? 20 : defaults.integer(forKey: Keys.menuBarLowPowerShare)
        menuBarLowPowerShare = min(80, max(1, storedShare))
        menuBarLowPowerBasis = MenuBarLowPowerShareBasis(rawValue: defaults.string(forKey: Keys.menuBarLowPowerBasis) ?? "") ?? .ofCharge
        menuBarLowPowerSide = MenuBarLowPowerShareSide(rawValue: defaults.string(forKey: Keys.menuBarLowPowerSide) ?? "") ?? .left

        let library: SavedTintLibrary
        if let data = defaults.data(forKey: Keys.savedTintLibrary),
           let decoded = try? JSONDecoder().decode(SavedTintLibrary.self, from: data) {
            library = decoded
        } else {
            library = .empty
        }
        savedTintLibrary = library

        let iconLibrary: SavedIconLibrary
        if let data = defaults.data(forKey: Keys.savedIconLibrary),
           let decoded = try? JSONDecoder().decode(SavedIconLibrary.self, from: data) {
            iconLibrary = decoded
        } else {
            iconLibrary = .empty
        }
        savedIconLibrary = iconLibrary

        if let raw = defaults.string(forKey: Keys.menuBarActiveSavedTint),
           let id = UUID(uuidString: raw),
           library.menuBar.contains(where: { $0.id == id }) {
            menuBarActiveSavedID = id
        } else {
            menuBarActiveSavedID = nil
        }
        if let raw = defaults.string(forKey: Keys.ringActiveSavedTint),
           let id = UUID(uuidString: raw),
           library.ring.contains(where: { $0.id == id }) {
            ringActiveSavedID = id
        } else {
            ringActiveSavedID = nil
        }
        if let raw = defaults.string(forKey: Keys.flowActiveSavedTint),
           let id = UUID(uuidString: raw),
           library.flow.contains(where: { $0.id == id }) {
            flowActiveSavedID = id
        } else {
            flowActiveSavedID = nil
        }
        if let raw = defaults.string(forKey: Keys.ringActiveSavedIcon),
           let id = UUID(uuidString: raw),
           iconLibrary.ring.contains(where: { $0.id == id }) {
            ringActiveSavedIconID = id
        } else {
            ringActiveSavedIconID = nil
        }
        if let raw = defaults.string(forKey: Keys.flowActiveSavedIcon),
           let id = UUID(uuidString: raw),
           iconLibrary.flow.contains(where: { $0.id == id }) {
            flowActiveSavedIconID = id
        } else {
            flowActiveSavedIconID = nil
        }

        if defaults.object(forKey: Keys.showChargeGlyphs) == nil {
            showChargeGlyphs = true
        } else {
            showChargeGlyphs = defaults.bool(forKey: Keys.showChargeGlyphs)
        }

        if defaults.object(forKey: Keys.pulseFlowIcons) == nil {
            pulseFlowIcons = true
        } else {
            pulseFlowIcons = defaults.bool(forKey: Keys.pulseFlowIcons)
        }

        if defaults.object(forKey: Keys.flowIconScale) == nil {
            flowIconScale = 1
        } else {
            flowIconScale = defaults.double(forKey: Keys.flowIconScale)
        }

        if defaults.object(forKey: Keys.showPopoverArrow) == nil {
            showPopoverArrow = false
        } else {
            showPopoverArrow = defaults.bool(forKey: Keys.showPopoverArrow)
        }

        if defaults.object(forKey: Keys.showStatusRings) == nil {
            showStatusRings = true
        } else {
            showStatusRings = defaults.bool(forKey: Keys.showStatusRings)
        }

        let splitRows: Bool
        if defaults.object(forKey: Keys.twoRingRows) == nil {
            splitRows = false
        } else {
            splitRows = defaults.bool(forKey: Keys.twoRingRows)
        }
        twoRingRows = splitRows

        ringOddRow = RingOddRow(rawValue: defaults.string(forKey: Keys.ringOddRow) ?? "") ?? .stagger

        let enabled = Self.restoredRingOrder(from: defaults)
        enabledRingSlots = Set(enabled)
        if let storedCatalog = defaults.stringArray(forKey: Keys.ringCatalog)?.compactMap(RingSlot.init(rawValue:)),
           !storedCatalog.isEmpty {
            ringCatalog = Self.uniqueSlots(storedCatalog)
        } else {
            ringCatalog = enabled + RingSlot.allCases.filter { !enabled.contains($0) }
        }

        let loadedRows: [[RingItem]]
        if let data = defaults.data(forKey: Keys.ringRows),
           let stored = try? JSONDecoder().decode([[RingItem]].self, from: data),
           !stored.isEmpty {
            loadedRows = stored
        } else {
            loadedRows = RingBoard.migratedRows(order: enabled, twoRows: splitRows)
        }
        let loadedDevices: [BluetoothRingDevice]
        if let data = defaults.data(forKey: Keys.bluetoothRingDevices),
           let stored = try? JSONDecoder().decode([BluetoothRingDevice].self, from: data) {
            loadedDevices = stored
        } else {
            loadedDevices = []
        }
        let hadLegacyRingParts = loadedRows.flatMap { $0 }.contains { $0.slot == nil && $0.ringID == nil && $0.part != nil }
        let linkedRows = RingBoard.linkedRows(loadedRows, devices: loadedDevices)
        ringRows = linkedRows
        ringRowIDs = linkedRows.map { _ in UUID() }
        bluetoothRingDevices = loadedDevices
        if let data = defaults.data(forKey: Keys.mobileRings),
           let stored = try? JSONDecoder().decode([MobileRingRecord].self, from: data) {
            mobileRings = stored
        } else {
            mobileRings = []
        }
        if let data = defaults.data(forKey: Keys.commandRings),
           let stored = try? JSONDecoder().decode([CommandRing].self, from: data) {
            commandRings = stored
        } else {
            commandRings = []
        }
        if defaults.object(forKey: Keys.commandRingInterval) == nil {
            commandRingInterval = 3
        } else {
            let stored = defaults.double(forKey: Keys.commandRingInterval)
            commandRingInterval = min(120, max(1, stored))
        }
        if let data = defaults.data(forKey: Keys.slotIconColors),
           let stored = try? JSONDecoder().decode([String: RingIconRGB].self, from: data) {
            slotIconColors = stored
        } else {
            slotIconColors = [:]
        }
        if let data = defaults.data(forKey: Keys.ringChargeBadges),
           let stored = try? JSONDecoder().decode([String: RingChargeBadgeStyle].self, from: data) {
            ringChargeBadges = stored
        } else {
            ringChargeBadges = [:]
        }
        if let data = defaults.data(forKey: Keys.ringCaptionLayouts),
           let stored = try? JSONDecoder().decode([String: RingCaptionLayout].self, from: data) {
            ringCaptionLayouts = stored
        } else {
            ringCaptionLayouts = [:]
        }
        chargeBoltStyle = ChargeBoltStyle(rawValue: defaults.string(forKey: Keys.chargeBoltStyle) ?? "") ?? .systemWhite
        let storedFull = defaults.string(forKey: Keys.fullChargeBoltStyle)
            ?? defaults.string(forKey: Keys.fullChargeBadge)
            ?? ""
        fullChargeBoltStyle = ChargeBoltStyle(rawValue: storedFull) ?? .fullGreen
        chargeBoltCustom = Self.boltColors(defaults, key: Keys.chargeBoltCustom, fallback: RingIconRGB(red: 1, green: 1, blue: 1))
        fullChargeBoltCustom = Self.boltColors(defaults, key: Keys.fullChargeBoltCustom, fallback: RingIconRGB(red: 0.2, green: 0.78, blue: 0.35))

        if defaults.object(forKey: Keys.showEnergyFlow) == nil {
            showEnergyFlow = true
        } else {
            showEnergyFlow = defaults.bool(forKey: Keys.showEnergyFlow)
        }

        if defaults.object(forKey: Keys.showTopApps) == nil {
            showTopApps = true
        } else {
            showTopApps = defaults.bool(forKey: Keys.showTopApps)
        }

        if defaults.object(forKey: Keys.showLowPower) == nil {
            showLowPower = true
        } else {
            showLowPower = defaults.bool(forKey: Keys.showLowPower)
        }
        lowPowerStrategy = defaults.string(forKey: Keys.lowPowerStrategy).flatMap(LowPowerPreset.init(rawValue:))
        lowPowerButtonLayout = LowPowerButtonLayout.resolved(
            stored: defaults.string(forKey: Keys.lowPowerButtonLayout)
        )
        lowPowerButtonVisibility = LowPowerButtonVisibility.resolved(
            stored: defaults.string(forKey: Keys.lowPowerButtonVisibility)
        )
        lowPowerButtonColor = LowPowerButtonColor.resolved(
            stored: defaults.string(forKey: Keys.lowPowerButtonColor)
        )
        lowPowerButtonTintExtent = LowPowerButtonTintExtent.resolved(
            stored: defaults.string(forKey: Keys.lowPowerButtonTintExtent)
        )
        if let data = defaults.data(forKey: Keys.lowPowerButtonCustomColor),
           let stored = try? JSONDecoder().decode(RingIconRGB.self, from: data) {
            lowPowerButtonCustomColor = stored
        } else {
            lowPowerButtonCustomColor = RingIconRGB(
                red: MenuBarTintSwatch.lowBatteryYellowRed,
                green: MenuBarTintSwatch.lowBatteryYellowGreen,
                blue: MenuBarTintSwatch.lowBatteryYellowBlue
            )
        }

        if defaults.object(forKey: Keys.showLocalIP) == nil {
            showLocalIP = true
        } else {
            showLocalIP = defaults.bool(forKey: Keys.showLocalIP)
        }

        if defaults.object(forKey: Keys.showBatteryCycle) == nil {
            showBatteryCycle = true
        } else {
            showBatteryCycle = defaults.bool(forKey: Keys.showBatteryCycle)
        }
        if defaults.object(forKey: Keys.showSettingsBlock) == nil {
            showSettingsBlock = true
        } else {
            showSettingsBlock = defaults.bool(forKey: Keys.showSettingsBlock)
        }
        batteryCapacityStyle = BatteryCapacityStyle.resolved(
            stored: defaults.string(forKey: Keys.batteryCapacityStyle)
        )
        if defaults.object(forKey: Keys.ipScopes) == nil {
            ipScopes = Set(IPAddressScope.allCases)
        } else {
            ipScopes = Set(defaults.stringArray(forKey: Keys.ipScopes)?.compactMap(IPAddressScope.init(rawValue:)) ?? [])
        }
        if defaults.object(forKey: Keys.ipFamilies) == nil {
            ipFamilies = [.ipv4]
        } else {
            ipFamilies = Set(defaults.stringArray(forKey: Keys.ipFamilies)?.compactMap(IPAddressFamily.init(rawValue:)) ?? [])
        }

        popoverOrder = Self.restoredPopoverOrder(from: defaults)
        topAppWindowMinutes = Self.clampedStoredInteger(
            defaults,
            key: Keys.topAppWindowMinutes,
            fallback: Self.defaultTopAppWindowMinutes,
            range: Self.topAppWindowRange
        )
        topAppIntervalSeconds = Self.clampedStoredInteger(
            defaults,
            key: Keys.topAppIntervalSeconds,
            fallback: Self.defaultTopAppIntervalSeconds,
            range: Self.topAppIntervalRange
        )
        topAppLimit = Self.clampedStoredInteger(
            defaults,
            key: Keys.topAppLimit,
            fallback: Self.defaultTopAppLimit,
            range: Self.topAppLimitRange
        )
        topAppsChart = TopAppsChartStyle.resolved(stored: defaults.string(forKey: Keys.topAppsChart))
        downloadHalfKilobytes = Self.clampedStoredInteger(
            defaults,
            key: Keys.downloadHalfKilobytes,
            fallback: Self.defaultHalfSpeedKilobytes,
            range: Self.halfSpeedRange
        )
        uploadHalfKilobytes = Self.clampedStoredInteger(
            defaults,
            key: Keys.uploadHalfKilobytes,
            fallback: Self.defaultHalfSpeedKilobytes,
            range: Self.halfSpeedRange
        )
        temperatureHalfCelsius = Self.clampedStoredInteger(
            defaults,
            key: Keys.temperatureHalfCelsius,
            fallback: Self.defaultTemperatureHalfCelsius,
            range: Self.temperatureHalfRange
        )
        temperatureUnit = TemperatureUnit.resolved(stored: defaults.string(forKey: Keys.temperatureUnit))
        swapHalfMegabytes = Self.clampedStoredInteger(
            defaults,
            key: Keys.swapHalfMegabytes,
            fallback: Self.defaultSwapHalfMegabytes(),
            range: Self.swapHalfLimit()
        )
        compressorHalfMegabytes = Self.clampedStoredInteger(
            defaults,
            key: Keys.compressorHalfMegabytes,
            fallback: Self.defaultSwapHalfMegabytes(),
            range: Self.swapHalfLimit()
        )
        overflowHalfMegabytes = Self.clampedStoredInteger(
            defaults,
            key: Keys.overflowHalfMegabytes,
            fallback: Self.defaultSwapHalfMegabytes(),
            range: Self.swapHalfLimit()
        )
        thermalNominalPercent = Self.clampedStoredInteger(
            defaults,
            key: Keys.thermalNominalPercent,
            fallback: 25,
            range: Self.thermalPercentRange
        )
        thermalFairPercent = Self.clampedStoredInteger(
            defaults,
            key: Keys.thermalFairPercent,
            fallback: 50,
            range: Self.thermalPercentRange
        )
        thermalSeriousPercent = Self.clampedStoredInteger(
            defaults,
            key: Keys.thermalSeriousPercent,
            fallback: 75,
            range: Self.thermalPercentRange
        )
        thermalCriticalPercent = Self.clampedStoredInteger(
            defaults,
            key: Keys.thermalCriticalPercent,
            fallback: 100,
            range: Self.thermalPercentRange
        )

        settingsButtonPlacement = SettingsButtonPlacement.resolved(
            stored: defaults.string(forKey: Keys.settingsButtonPlacement)
        )
        settingsButtonHost = SettingsButtonHost.resolved(
            stored: defaults.string(forKey: Keys.settingsButtonHost)
        )

        if defaults.object(forKey: Keys.automaticallyCheckForUpdates) == nil {
            automaticallyCheckForUpdates = true
        } else {
            automaticallyCheckForUpdates = defaults.bool(forKey: Keys.automaticallyCheckForUpdates)
        }

        let storedMotion = defaults.string(forKey: Keys.motionStyle)
            ?? defaults.string(forKey: Keys.legacyEnergyMotion)
        let resolvedMotion = EnergyMotionStyle.resolved(stored: storedMotion)
        motionStyle = resolvedMotion
        if defaults.object(forKey: Keys.motionFrameRate) == nil {
            motionFrameRate = .hz60
        } else {
            motionFrameRate = EnergyMotionFrameRate.resolved(stored: defaults.integer(forKey: Keys.motionFrameRate))
        }
        language = AppLanguage.resolved(stored: defaults.string(forKey: Keys.language))
        ensureOnePopoverBlockVisible()
        keepSettingsButtonOffHiddenHost()
        alignPreviousDefaults()
        offerCompressorBesideSwapIfNeeded()
        offerOverflowBesideMemoryRingsIfNeeded()

        store.set(resolvedMotion.rawValue, forKey: Keys.motionStyle)
        store.set(settingsButtonPlacement.rawValue, forKey: Keys.settingsButtonPlacement)
        store.set(settingsButtonHost.rawValue, forKey: Keys.settingsButtonHost)
        store.set(showSettingsBlock, forKey: Keys.showSettingsBlock)
        store.set(lowPowerButtonLayout.rawValue, forKey: Keys.lowPowerButtonLayout)
        store.set(lowPowerButtonVisibility.rawValue, forKey: Keys.lowPowerButtonVisibility)
        store.set(batteryCapacityStyle.rawValue, forKey: Keys.batteryCapacityStyle)
        store.set(MenuBarIconStyle.from(outlined: outlined, digits: digits).rawValue, forKey: Keys.iconStyle)
        store.set(outlined, forKey: Keys.iconOutlined)
        store.set(digits.rawValue, forKey: Keys.digitPlacement)
        persistTint()
        persistRingTint()
        persistFlowTint()
        persistSavedTintLibrary()
        persistRingIcons()
        persistFlowIcons()
        if defaults.object(forKey: Keys.legacyEnergyMotion) != nil {
            store.removeObject(forKey: Keys.legacyEnergyMotion)
        }
        clearLegacyAppleLanguages()
        if hadLegacyRingParts {
            persistRingRows()
            persistBluetoothDevices()
        }
    }

    var lowBatteryTintEnabled: Bool {
        menuBarTint.preset != .off
    }

    func applyTintPreset(_ preset: MenuBarTintPreset) {
        menuBarActiveSavedID = nil
        if preset == .custom {
            if menuBarTint.preset == .off {
                menuBarTint = MenuBarTintScheme.systemDefault.markedCustom()
            } else {
                menuBarTint = menuBarTint.markedCustom()
            }
            return
        }
        menuBarTint = .preset(preset)
    }

    func applyRingTintPreset(_ preset: PopoverTintPreset) {
        ringActiveSavedID = nil
        if preset == .custom {
            ringTint = ringTint.markedCustom()
            return
        }
        ringTint = .preset(preset)
        if let themePalette = preset.themePalette {
            palette = themePalette
        }
    }

    func applyFlowTintPreset(_ preset: PopoverTintPreset) {
        flowActiveSavedID = nil
        if preset == .custom {
            flowTint = flowTint.markedCustom()
            return
        }
        flowTint = .preset(preset)
        if let themePalette = preset.themePalette {
            palette = themePalette
        }
    }

    func applyRingIconPreset(_ preset: RingIconPreset) {
        ringActiveSavedIconID = nil
        if preset == .custom {
            ringIcons = ringIcons.markedCustom()
            return
        }
        ringIcons = .preset(preset)
    }

    func applyFlowIconPreset(_ preset: FlowIconPreset) {
        flowActiveSavedIconID = nil
        if preset == .custom {
            flowIcons = flowIcons.markedCustom()
            return
        }
        flowIcons = .preset(preset)
    }

    @discardableResult
    func saveMenuBarTintPreset(named name: String) -> UUID? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let before = Set(savedTintLibrary.menuBar.map(\.id))
        savedTintLibrary = savedTintLibrary.addingMenuBar(name: trimmed, scheme: menuBarTint)
        let id = savedTintLibrary.menuBar.first(where: { !before.contains($0.id) })?.id
            ?? savedTintLibrary.menuBar.last?.id
        guard let id else { return nil }
        isApplyingSavedTint = true
        menuBarActiveSavedID = id
        isApplyingSavedTint = false
        return id
    }

    @discardableResult
    func updateMenuBarTintPreset() -> Bool {
        guard let id = menuBarActiveSavedID,
              savedTintLibrary.menuBar.contains(where: { $0.id == id }) else { return false }
        savedTintLibrary = savedTintLibrary.updatingMenuBar(id: id, scheme: menuBarTint)
        return true
    }

    @discardableResult
    func saveRingTintPreset(named name: String) -> UUID? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let before = Set(savedTintLibrary.ring.map(\.id))
        savedTintLibrary = savedTintLibrary.addingRing(name: trimmed, settings: ringTint)
        let id = savedTintLibrary.ring.first(where: { !before.contains($0.id) })?.id
            ?? savedTintLibrary.ring.last?.id
        guard let id else { return nil }
        isApplyingSavedTint = true
        ringActiveSavedID = id
        isApplyingSavedTint = false
        return id
    }

    @discardableResult
    func updateRingTintPreset() -> Bool {
        guard let id = ringActiveSavedID,
              savedTintLibrary.ring.contains(where: { $0.id == id }) else { return false }
        savedTintLibrary = savedTintLibrary.updatingRing(id: id, settings: ringTint)
        return true
    }

    @discardableResult
    func saveFlowTintPreset(named name: String) -> UUID? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let before = Set(savedTintLibrary.flow.map(\.id))
        savedTintLibrary = savedTintLibrary.addingFlow(name: trimmed, settings: flowTint)
        let id = savedTintLibrary.flow.first(where: { !before.contains($0.id) })?.id
            ?? savedTintLibrary.flow.last?.id
        guard let id else { return nil }
        isApplyingSavedTint = true
        flowActiveSavedID = id
        isApplyingSavedTint = false
        return id
    }

    @discardableResult
    func updateFlowTintPreset() -> Bool {
        guard let id = flowActiveSavedID,
              savedTintLibrary.flow.contains(where: { $0.id == id }) else { return false }
        savedTintLibrary = savedTintLibrary.updatingFlow(id: id, settings: flowTint)
        return true
    }

    @discardableResult
    func saveRingIconPreset(named name: String) -> UUID? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let before = Set(savedIconLibrary.ring.map(\.id))
        savedIconLibrary = savedIconLibrary.addingRing(name: trimmed, settings: ringIcons)
        let id = savedIconLibrary.ring.first(where: { !before.contains($0.id) })?.id
            ?? savedIconLibrary.ring.last?.id
        guard let id else { return nil }
        isApplyingSavedIcon = true
        ringActiveSavedIconID = id
        isApplyingSavedIcon = false
        return id
    }

    @discardableResult
    func updateRingIconPreset() -> Bool {
        guard let id = ringActiveSavedIconID,
              savedIconLibrary.ring.contains(where: { $0.id == id }) else { return false }
        savedIconLibrary = savedIconLibrary.updatingRing(id: id, settings: ringIcons)
        return true
    }

    @discardableResult
    func saveFlowIconPreset(named name: String) -> UUID? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let before = Set(savedIconLibrary.flow.map(\.id))
        savedIconLibrary = savedIconLibrary.addingFlow(name: trimmed, settings: flowIcons)
        let id = savedIconLibrary.flow.first(where: { !before.contains($0.id) })?.id
            ?? savedIconLibrary.flow.last?.id
        guard let id else { return nil }
        isApplyingSavedIcon = true
        flowActiveSavedIconID = id
        isApplyingSavedIcon = false
        return id
    }

    @discardableResult
    func updateFlowIconPreset() -> Bool {
        guard let id = flowActiveSavedIconID,
              savedIconLibrary.flow.contains(where: { $0.id == id }) else { return false }
        savedIconLibrary = savedIconLibrary.updatingFlow(id: id, settings: flowIcons)
        return true
    }

    func applySavedMenuBarTint(id: UUID) {
        guard let item = savedTintLibrary.menuBar.first(where: { $0.id == id }) else { return }
        isApplyingSavedTint = true
        menuBarActiveSavedID = id
        menuBarTint = item.payload
        isApplyingSavedTint = false
    }

    func applySavedRingTint(id: UUID) {
        guard let item = savedTintLibrary.ring.first(where: { $0.id == id }) else { return }
        isApplyingSavedTint = true
        ringActiveSavedID = id
        ringTint = item.payload
        isApplyingSavedTint = false
    }

    func applySavedFlowTint(id: UUID) {
        guard let item = savedTintLibrary.flow.first(where: { $0.id == id }) else { return }
        isApplyingSavedTint = true
        flowActiveSavedID = id
        flowTint = item.payload
        isApplyingSavedTint = false
    }

    func applySavedRingIcon(id: UUID) {
        guard let item = savedIconLibrary.ring.first(where: { $0.id == id }) else { return }
        isApplyingSavedIcon = true
        ringActiveSavedIconID = id
        ringIcons = item.payload
        isApplyingSavedIcon = false
    }

    func applySavedFlowIcon(id: UUID) {
        guard let item = savedIconLibrary.flow.first(where: { $0.id == id }) else { return }
        isApplyingSavedIcon = true
        flowActiveSavedIconID = id
        flowIcons = item.payload
        isApplyingSavedIcon = false
    }

    func deleteSavedMenuBarTint(id: UUID) {
        savedTintLibrary = savedTintLibrary.removingMenuBar(id: id)
        if menuBarActiveSavedID == id {
            menuBarActiveSavedID = nil
        }
    }

    func deleteSavedRingTint(id: UUID) {
        savedTintLibrary = savedTintLibrary.removingRing(id: id)
        if ringActiveSavedID == id {
            ringActiveSavedID = nil
        }
    }

    func deleteSavedFlowTint(id: UUID) {
        savedTintLibrary = savedTintLibrary.removingFlow(id: id)
        if flowActiveSavedID == id {
            flowActiveSavedID = nil
        }
    }

    func deleteSavedRingIcon(id: UUID) {
        savedIconLibrary = savedIconLibrary.removingRing(id: id)
        if ringActiveSavedIconID == id {
            ringActiveSavedIconID = nil
        }
    }

    func deleteSavedFlowIcon(id: UUID) {
        savedIconLibrary = savedIconLibrary.removingFlow(id: id)
        if flowActiveSavedIconID == id {
            flowActiveSavedIconID = nil
        }
    }

    /// One pass for installs that already saved the previous built-in defaults.
    private func alignPreviousDefaults() {
        let revisionKey = "settingsDefaultsRevision"
        if store.integer(forKey: revisionKey) < 2 {
        if store.object(forKey: Keys.showPopoverArrow) != nil, showPopoverArrow {
            showPopoverArrow = false
            store.set(false, forKey: Keys.showPopoverArrow)
        }
        if settingsButtonPlacement == .insideBlock {
            settingsButtonPlacement = .rightClickOnly
        }
        let previousRings: [RingSlot] = [.battery, .cpu, .gpu, .memory, .disk, .download, .upload, .thermalState]
        if ringOrder == previousRings {
            ringCatalog = Self.uniqueSlots(Self.defaultRingOrder)
            enabledRingSlots = Set(Self.defaultRingOrder)
            store.set(ringCatalog.map(\.rawValue), forKey: Keys.ringCatalog)
            storeVisibleRings()
        }
        if ringActiveSavedID == nil, ringTint.preset == .semantic {
            ringTint = .preset(.system)
            persistRingTint()
        }
        if flowActiveSavedID == nil, flowTint.preset == .semantic {
            flowTint = .preset(.system)
            persistFlowTint()
        }
        if topAppLimit == 5 {
            topAppLimit = Self.defaultTopAppLimit
            store.set(topAppLimit, forKey: Keys.topAppLimit)
        }
        if topAppsChart == .list {
            topAppsChart = .bars
            store.set(topAppsChart.rawValue, forKey: Keys.topAppsChart)
        }
        if ipScopes == [.local] {
            ipScopes = Set(IPAddressScope.allCases)
            store.set(ipScopes.map(\.rawValue).sorted(), forKey: Keys.ipScopes)
        }
        if ipFamilies == [.ipv4, .ipv6] {
            ipFamilies = [.ipv4]
            store.set([IPAddressFamily.ipv4.rawValue], forKey: Keys.ipFamilies)
        }
        store.set(2, forKey: revisionKey)
        }
        if store.integer(forKey: revisionKey) < 3 {
            if topAppIntervalSeconds == 10 {
                topAppIntervalSeconds = Self.defaultTopAppIntervalSeconds
                store.set(topAppIntervalSeconds, forKey: Keys.topAppIntervalSeconds)
            }
            store.set(3, forKey: revisionKey)
        }
        if store.integer(forKey: revisionKey) < 4 {
            if store.stringArray(forKey: Keys.popoverOrder) == Self.previousDefaultPopoverOrder {
                let order = Self.defaultPopoverOrder()
                popoverOrder = order
                store.set(order.map(\.rawValue), forKey: Keys.popoverOrder)
            } else if store.object(forKey: Keys.popoverOrder) == nil {
                store.set(popoverOrder.map(\.rawValue), forKey: Keys.popoverOrder)
            }
            store.set(4, forKey: revisionKey)
        }
        if store.integer(forKey: revisionKey) < 5 {
            let matchedIcons = ringIcons.adoptingMatchedGPUMark()
            if matchedIcons != ringIcons {
                ringIcons = matchedIcons
            }
            var library = savedIconLibrary
            var libraryChanged = false
            for index in library.ring.indices {
                let matched = library.ring[index].payload.adoptingMatchedGPUMark()
                if matched != library.ring[index].payload {
                    library.ring[index].payload = matched
                    libraryChanged = true
                }
            }
            if libraryChanged {
                savedIconLibrary = library
            }
            store.set(5, forKey: revisionKey)
        }
    }

    /// People who already show 交换 were looking at compressor bytes under that name.
    /// Offer a real 压缩 ring once, placed after 交换, without forcing it later.
    private func offerCompressorBesideSwapIfNeeded() {
        guard !store.bool(forKey: Keys.didSplitSwapCompressor) else { return }
        store.set(true, forKey: Keys.didSplitSwapCompressor)
        guard enabledRingSlots.contains(.swap), !enabledRingSlots.contains(.compressor) else { return }
        setRingSlot(.compressor, visible: true)
        placeRing(.compressor, after: .swap)
        storeVisibleRings()
    }

    /// Offer 内存溢出压力 once beside 压缩 or 交换, for people who already watch those rings.
    private func offerOverflowBesideMemoryRingsIfNeeded() {
        guard !store.bool(forKey: Keys.didOfferOverflowRing) else { return }
        store.set(true, forKey: Keys.didOfferOverflowRing)
        let watchesMemoryOverflow = enabledRingSlots.contains(.swap) || enabledRingSlots.contains(.compressor)
        guard watchesMemoryOverflow, !enabledRingSlots.contains(.overflow) else { return }
        setRingSlot(.overflow, visible: true)
        if enabledRingSlots.contains(.compressor) {
            placeRing(.overflow, after: .compressor)
        } else {
            placeRing(.overflow, after: .swap)
        }
        storeVisibleRings()
    }

    private func placeRing(_ slot: RingSlot, after anchor: RingSlot) {
        guard let row = ringRows.firstIndex(where: { items in items.contains { $0.slot == anchor } }),
              let slotIndex = ringRows[row].firstIndex(where: { $0.slot == slot }),
              let anchorIndex = ringRows[row].firstIndex(where: { $0.slot == anchor }),
              slotIndex != anchorIndex + 1
        else { return }
        let item = ringRows[row].remove(at: slotIndex)
        let insertAt = slotIndex < anchorIndex ? anchorIndex : anchorIndex + 1
        ringRows[row].insert(item, at: min(insertAt, ringRows[row].count))
        persistRingRows()
    }

    private func persistTint() {
        if let data = try? JSONEncoder().encode(menuBarTint) {
            store.set(data, forKey: Keys.menuBarTint)
        }
        store.set(menuBarTint.preset != .off, forKey: Keys.lowBatteryTintEnabled)
    }

    private func persistRingTint() {
        if let data = try? JSONEncoder().encode(ringTint) {
            store.set(data, forKey: Keys.ringTint)
        }
    }

    private func persistFlowTint() {
        if let data = try? JSONEncoder().encode(flowTint) {
            store.set(data, forKey: Keys.flowTint)
        }
    }

    private func persistRingIcons() {
        if let data = try? JSONEncoder().encode(ringIcons) {
            store.set(data, forKey: Keys.ringIcons)
        }
    }

    private func persistFlowIcons() {
        if let data = try? JSONEncoder().encode(flowIcons) {
            store.set(data, forKey: Keys.flowIcons)
        }
    }

    private func persistSavedTintLibrary() {
        if let data = try? JSONEncoder().encode(savedTintLibrary) {
            store.set(data, forKey: Keys.savedTintLibrary)
        }
    }

    private func persistSavedIconLibrary() {
        if let data = try? JSONEncoder().encode(savedIconLibrary) {
            store.set(data, forKey: Keys.savedIconLibrary)
        }
    }

    /// In-app language is resolved from `*.lproj` at runtime. Writing
    /// `AppleLanguages` only takes effect on the next launch and fights live switching.
    private func clearLegacyAppleLanguages() {
        store.removeObject(forKey: Keys.appleLanguages)
    }
}
