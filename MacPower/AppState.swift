import AppKit
import CoreBluetooth
import CoreServices
import Observation
import ServiceManagement
import SwiftUI

@MainActor
@Observable
final class AppState {
    var snapshot: PowerSnapshot = .empty
    var metrics: SystemSnapshot = .empty
    var settings = AppSettings()
    var launchAtLoginEnabled = SMAppService.mainApp.status == .enabled
    var bluetoothAccess: CBManagerAuthorization = CBManager.authorization
    var lowPowerNeedsAdmin = false
    var isPopoverOpen = false
    var topApps: TopAppList = .measuring
    var lowPowerPreset: LowPowerPreset?
    /// Whether Low Power Mode is on for the power source in use right now.
    var lowPowerNow: Bool?
    var lowPowerBusy = false
    var lowPowerChangeFailed = false
    var localIPInterfaces: [LocalIPInterfaceAddress] = []
    var publicIPv4: String?
    var publicIPv6: String?
    var publicIPv4Failed = false
    var publicIPv6Failed = false
    var bluetoothDevices: [BluetoothSeenDevice] = []
    /// iPhone and Apple Watch readings from the lockdown helper. Empty when none are trusted and reachable.
    var mobileDevices: [MobileBatteryDevice] = []
    /// A device is plugged in or listed, but this Mac has no matching Trust record.
    var mobileNeedsTrust = false
    /// Latest number printed by each command ring. Missing means the command has not succeeded yet.
    var commandReadings: [UUID: Double] = [:]
    var bluetoothScanWanted = false {
        didSet { syncBluetoothMonitoring() }
    }
    @ObservationIgnored
    private var armedExternalPower: Bool?
    @ObservationIgnored
    private var reapplyStrategyWhenIdle = false
    var launchAtLoginError: String?
    @ObservationIgnored
    var onLanguageChange: (() -> Void)?
    @ObservationIgnored
    var onPopoverChromeChange: (() -> Void)?
    /// Ring rows gained or lost a cell while the panel is open. The window size is not SwiftUI's frame.
    @ObservationIgnored
    var onPopoverLayoutChange: (() -> Void)?
    @ObservationIgnored
    var onMenuBarNeedsRefresh: (() -> Void)?
    /// First interactive launch shows the menu-bar guide. Login launches stay quiet.
    var showsWelcomeGuide = false
    @ObservationIgnored
    private let launchedAtLogin: Bool

    let telemetry = PowerTelemetryService()
    let metricsService = SystemMetricsService()
    @ObservationIgnored
    private let topAppSampler = TopAppSampler()
    @ObservationIgnored
    private let localIPService = LocalIPService()
    @ObservationIgnored
    private var samplingTopApps = false
    @ObservationIgnored
    private let updateChecker = UpdateChecker()
    @ObservationIgnored
    private var updateCheckLoop: Task<Void, Never>?
    @ObservationIgnored private var bluetoothTask: Task<Void, Never>?
    @ObservationIgnored private var bluetoothPollInterval: TimeInterval?
    @ObservationIgnored private var bluetoothSlowTask: Task<Void, Never>?
    @ObservationIgnored private var bluetoothSlowGeneration = 0
    /// Cancelled when the panel closes, so a late tick does not scan in the background.
    @ObservationIgnored private var popoverFollowUp: Task<Void, Never>?
    @ObservationIgnored private var bluetoothProfiler: [BluetoothSeenDevice] = []
    @ObservationIgnored private var bluetoothProfilerAt = Date.distantPast
    @ObservationIgnored private var bluetoothCharging: [String: Set<BluetoothBatteryPart>] = [:]
    @ObservationIgnored private var bluetoothChargingAt = Date.distantPast
    @ObservationIgnored private var bluetoothLevelMemory: [String: BluetoothLevelMemory] = [:]
    /// The Bluetooth explanation is once per launch. Denying it must not pop again every two seconds.
    @ObservationIgnored private var bluetoothAccessOffered = false
    @ObservationIgnored private var commandTask: Task<Void, Never>?
    @ObservationIgnored private var mobileTask: Task<Void, Never>?
    @ObservationIgnored private var mobilePollInterval: TimeInterval?
    @ObservationIgnored private var mobileLastRefreshedAt: Date = .distantPast
    @ObservationIgnored private var mobileRefreshInFlight = false
    @ObservationIgnored private var mobileSeenAt: [String: Date] = [:]
    @ObservationIgnored private var settingsWindowOpen = false

    private var settingsWindow: NSWindow?
    @ObservationIgnored
    private var settingsCloseObserver: NSObjectProtocol?

    init(launchedAtLogin: Bool? = nil) {
        self.launchedAtLogin = launchedAtLogin ?? LoginLaunch.isCurrent()
        telemetry.onChange = { [weak self] snapshot in
            guard let self else { return }
            self.snapshot = snapshot
            self.onMenuBarNeedsRefresh?()
            self.noteExternalPower(snapshot.externalConnected)
        }
        metricsService.onChange = { [weak self] metrics in
            self?.metrics = metrics
        }
        settings.onMenuBarChromeChange = { [weak self] in
            self?.onMenuBarNeedsRefresh?()
        }
        topAppSampler.onChange = { [weak self] list in
            self?.topApps = list
        }
        metricsService.needs = { [weak self] in
            self?.metricNeeds() ?? .init()
        }
        telemetry.wantsPackTemperature = { [weak self] in
            self?.settings.ringOrder.contains(.batteryTemperature) == true
        }
        telemetry.start()
        metricsService.start()
        launchAtLoginEnabled = SMAppService.mainApp.status == .enabled
        startAutomaticUpdateChecks()
        presentStartupUI()
        settings.onTopAppSamplingChange = { [weak self] in
            self?.syncTopAppSampling()
        }
        localIPService.onChange = { [weak self] snapshot in
            guard let self else { return }
            self.localIPInterfaces = snapshot.interfaces
            self.publicIPv4 = snapshot.publicIPv4
            self.publicIPv6 = snapshot.publicIPv6
            self.publicIPv4Failed = snapshot.publicIPv4Failed
            self.publicIPv6Failed = snapshot.publicIPv6Failed
        }
        settings.onLocalIPChange = { [weak self] in
            self?.syncLocalIP(fetchPublic: self?.isPopoverOpen == true)
        }
        settings.onBluetoothDevicesChange = { [weak self] in
            self?.syncBluetoothMonitoring()
        }
        BluetoothBatteryReader.onAccessGranted = { [weak self] in
            Task {
                self?.refreshPermissionStatus()
                await self?.refreshBluetoothNow()
            }
        }
        settings.onCommandRingsChange = { [weak self] in
            self?.syncCommandMonitoring()
        }
        syncTopAppSampling()
        syncLocalIP(fetchPublic: false)
        syncCommandMonitoring()
        if !Self.isRunningTests {
            syncBluetoothMonitoring()
            syncMobileMonitoring()
        }
    }

    func setPopoverOpen(_ open: Bool) {
        isPopoverOpen = open
        telemetry.setPopoverOpen(open)
        metricsService.setPopoverOpen(open)
        syncPopoverExtras()
        syncLocalIP(fetchPublic: open)
        syncBluetoothMonitoring()
        syncCommandMonitoring()
        syncMobileMonitoring()
        schedulePopoverFollowUp(open)
    }

    /// One pass shortly after the panel opens, so a reading that was not ready
    /// on the first tick does not wait out the full period.
    private func schedulePopoverFollowUp(_ open: Bool) {
        popoverFollowUp?.cancel()
        popoverFollowUp = nil
        guard open else { return }
        popoverFollowUp = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 500_000_000)
            guard !Task.isCancelled, let self, self.isPopoverOpen else { return }
            await self.refreshPeriodicSnapshots()
        }
    }

    private func refreshPeriodicSnapshots() async {
        await refreshBluetoothNow()
        if isPopoverOpen || settingsWindowOpen {
            await refreshMobileNow()
        }
        if isPopoverOpen, !settings.commandRings.isEmpty {
            await refreshCommandRings()
        }
        telemetry.refreshNow()
        metricsService.refreshNow()
        if samplingTopApps {
            topAppSampler.sampleNow()
        }
    }

    /// Headset percents refresh every 2 seconds while the panel, settings, or
    /// device picker is open. With those closed, ask every 15 minutes.
    /// `system_profiler` and the accessory charging scan are slower, so they
    /// run beside that loop and never hold the percent back.
    func syncBluetoothMonitoring() {
        guard !Self.isRunningTests else { return }
        let interval = BluetoothBatterySchedule.interval(
            popoverOpen: isPopoverOpen,
            settingsOpen: settingsWindowOpen,
            pickerOpen: bluetoothScanWanted
        )
        guard interval != bluetoothPollInterval || bluetoothTask == nil else { return }
        bluetoothTask?.cancel()
        bluetoothTask = nil
        bluetoothPollInterval = interval
        if interval > BluetoothBatterySchedule.activeInterval {
            bluetoothSlowGeneration += 1
            bluetoothSlowTask?.cancel()
            bluetoothSlowTask = nil
        }
        let nanos = UInt64(interval * 1_000_000_000)
        bluetoothTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refreshBluetoothNow()
                try? await Task.sleep(nanoseconds: nanos)
            }
        }
    }

    /// Command rings run a shell only while the panel is open.
    func syncCommandMonitoring() {
        let needed = isPopoverOpen && !settings.commandRings.isEmpty
        if needed {
            guard commandTask == nil else { return }
            commandTask = Task { [weak self] in
                while !Task.isCancelled {
                    await self?.refreshCommandRings()
                    let seconds = self?.settings.commandRingInterval ?? 3
                    let nanos = UInt64(max(1, seconds) * 1_000_000_000)
                    try? await Task.sleep(nanoseconds: nanos)
                }
            }
        } else {
            commandTask?.cancel()
            commandTask = nil
        }
    }

    /// Every 15s while the panel or settings is open, and every 15 minutes while
    /// both are closed. Opening asks immediately.
    func syncMobileMonitoring() {
        guard !Self.isRunningTests else { return }
        let interval = MobileBatterySchedule.interval(
            popoverOpen: isPopoverOpen,
            settingsOpen: settingsWindowOpen
        )
        guard interval != mobilePollInterval || mobileTask == nil else { return }
        mobileTask?.cancel()
        mobileTask = nil
        mobilePollInterval = interval
        let nanos = UInt64(interval * 1_000_000_000)
        mobileTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refreshMobileNow()
                try? await Task.sleep(nanoseconds: nanos)
            }
        }
    }

    func refreshMobileNow() async {
        guard !mobileRefreshInFlight else { return }
        mobileRefreshInFlight = true
        defer { mobileRefreshInFlight = false }
        let snapshot = await MobileBatteryReader.load()
        mobileLastRefreshedAt = Date()
        let kept = MobileBatteryHold.apply(
            latest: snapshot.devices,
            previous: mobileDevices,
            seenAt: &mobileSeenAt,
            now: mobileLastRefreshedAt
        )
        let changed = mobileDevices != kept || mobileNeedsTrust != snapshot.needsTrust
        mobileDevices = kept
        settings.adoptMobileDevices(kept)
        mobileNeedsTrust = snapshot.needsTrust
        if changed { onPopoverLayoutChange?() }
    }

    func refreshCommandRings() async {
        let rings = settings.commandRings
        let readings = await Task.detached(priority: .utility) {
            var values: [UUID: Double] = [:]
            for ring in rings {
                if let value = CommandRingRunner.value(command: ring.command) {
                    values[ring.id] = value
                }
            }
            return values
        }.value
        commandReadings = readings
    }

    func refreshBluetoothNow() async {
        if isPopoverOpen || settingsWindowOpen || bluetoothScanWanted {
            offerBluetoothAccessIfNeeded()
        }
        refreshPermissionStatus()
        publishBluetooth(live: BluetoothBatteryReader.liveDevices())
        startBluetoothSlowRefreshIfNeeded()
    }

    /// Shows a just-connected headset before the slow Bluetooth scan finishes.
    private func publishBluetooth(live: [BluetoothSeenDevice]) {
        var next = BluetoothBatteryReader.merge(profiler: bluetoothProfiler, live: live)
        let knownAddresses = Set(next.map(\.address))
        for saved in settings.bluetoothRingDevices where !knownAddresses.contains(saved.address) {
            next.append(BluetoothSeenDevice(
                address: saved.address,
                name: saved.name,
                connected: false,
                levels: [:],
                productID: saved.productID,
                minorType: saved.minorType,
                vendorID: saved.vendorID
            ))
        }
        next = BluetoothBatteryReader.applyingAccessoryPowerSources(next)
        next = BluetoothBatteryReader.applyingAccessoryCharging(next, chargingByAddress: bluetoothCharging)
        next = BluetoothLevelHold.apply(&bluetoothLevelMemory, to: next, now: Date())
        let layoutChanged = bluetoothLayoutSignature(bluetoothDevices) != bluetoothLayoutSignature(next)
        bluetoothDevices = next
        settings.refreshBluetoothNames(from: next)
        for device in next where !device.levels.isEmpty {
            settings.addBluetoothDevice(device)
        }
        if layoutChanged { onPopoverLayoutChange?() }
    }

    private func bluetoothLayoutSignature(_ devices: [BluetoothSeenDevice]) -> [String] {
        devices.map { "\($0.address)|\($0.connected)|\($0.levels.isEmpty)" }.sorted()
    }

    private func startBluetoothSlowRefreshIfNeeded() {
        let profilerStale = Date().timeIntervalSince(bluetoothProfilerAt) > 15
        let chargingStale = Date().timeIntervalSince(bluetoothChargingAt) > 15
        guard profilerStale || chargingStale, bluetoothSlowTask == nil else { return }
        bluetoothSlowGeneration += 1
        let generation = bluetoothSlowGeneration
        bluetoothSlowTask = Task { @MainActor [weak self] in
            guard let self else { return }
            if profilerStale {
                let profiler = await BluetoothBatteryReader.profilerDevices()
                if !Task.isCancelled {
                    self.bluetoothProfiler = profiler
                    self.bluetoothProfilerAt = Date()
                }
            }
            if chargingStale, !Task.isCancelled {
                let charging = BluetoothBatteryReader.accessoryCharging()
                if !Task.isCancelled {
                    self.bluetoothCharging = charging
                    self.bluetoothChargingAt = Date()
                }
            }
            if !Task.isCancelled {
                self.publishBluetooth(live: BluetoothBatteryReader.liveDevices())
            }
            if self.bluetoothSlowGeneration == generation {
                self.bluetoothSlowTask = nil
            }
        }
    }

    private func metricNeeds() -> SystemMetricsService.Needs {
        guard settings.showStatusRings else { return .init() }
        let slots = settings.ringOrder
        return SystemMetricsService.Needs(
            cpu: slots.contains(.cpu),
            gpu: slots.contains(.gpu),
            memory: slots.contains(.memory),
            disk: slots.contains(.disk),
            pressure: slots.contains(.memoryPressure),
            swap: slots.contains(.swap),
            compressor: slots.contains(.compressor),
            overflow: slots.contains(.overflow),
            network: slots.contains(.download) || slots.contains(.upload) || slots.contains(.speedPair)
        )
    }

    func syncPopoverExtras() {
        syncTopAppSampling()
        if isPopoverOpen, settings.showLowPower, !lowPowerBusy {
            refreshLowPowerReading()
            lowPowerChangeFailed = false
        }
    }

    private func syncLocalIP(fetchPublic: Bool) {
        localIPService.apply(
            enabled: settings.showLocalIP,
            scopes: settings.ipScopes,
            families: settings.ipFamilies,
            fetchPublic: fetchPublic
        )
    }

    private func syncTopAppSampling() {
        topAppSampler.configure(
            interval: TimeInterval(settings.topAppIntervalSeconds),
            window: .seconds(settings.topAppWindowMinutes * 60),
            limit: settings.topAppLimit
        )
        if settings.showTopApps, !samplingTopApps {
            samplingTopApps = true
            topAppSampler.start()
        } else if !settings.showTopApps, samplingTopApps {
            samplingTopApps = false
            topAppSampler.stop()
            topApps = .measuring
        }
    }

    func refreshPermissionStatus() {
        bluetoothAccess = CBManager.authorization
        lowPowerNeedsAdmin = LowPowerModeController.needsAdminPrompt()
    }

    func grantLowPowerAccess() async {
        _ = await LowPowerModeController.grantAccess()
        refreshPermissionStatus()
    }

    func openBluetoothSettings() {
        NSWorkspace.shared.open(LoginLaunch.bluetoothSettingsURL)
    }

    /// Shown the first time this launch needs headset battery. The settings row
    /// already explains itself, so its button goes straight to the system dialog.
    private func offerBluetoothAccessIfNeeded() {
        guard !Self.isRunningTests else { return }
        guard BluetoothAccessPrompt.shouldExplain(
            notDetermined: CBManager.authorization == .notDetermined,
            alreadyOffered: bluetoothAccessOffered
        ) else { return }
        bluetoothAccessOffered = true
        let language = settings.language
        let why = Localization.string("settings.permissions.bluetooth.why", language: language)
        let next = Localization.string("permission.bluetooth.next", language: language)
        let allowed = PermissionExplanation.confirm(
            title: Localization.string("permission.bluetooth.title", language: language),
            message: "\(why)\n\n\(next)",
            confirm: Localization.string("permission.bluetooth.continue", language: language),
            cancel: Localization.string("permission.bluetooth.later", language: language)
        )
        if allowed {
            BluetoothBatteryReader.prepareAccess()
        }
    }

    /// The panel change is about to ask for an administrator password.
    /// Settings already shows the reason, so this is only for that moment.
    private func confirmLowPowerAdmin() -> Bool {
        guard !Self.isRunningTests else { return true }
        guard LowPowerModeController.needsAdminPrompt() else { return true }
        let language = settings.language
        let why = Localization.string("settings.permissions.lowPower.why", language: language)
        let next = Localization.string("permission.lowPower.next", language: language)
        return PermissionExplanation.confirm(
            title: Localization.string("permission.lowPower.title", language: language),
            message: "\(why)\n\n\(next)",
            confirm: Localization.string("permission.lowPower.continue", language: language),
            cancel: Localization.string("permission.lowPower.cancel", language: language)
        )
    }

    func setLowPowerStrategy(_ preset: LowPowerPreset) {
        guard !lowPowerBusy else { return }
        let previousStrategy = settings.lowPowerStrategy
        let previousNow = lowPowerNow
        let external = snapshot.externalConnected
        let predictedNow = external ? preset.ac : preset.battery
        // Title and the current-mode icon publish together. Busy stays off the view:
        // disabling the row dims it, then a later tick undims it and the block flashes.
        updateLowPowerAppearance {
            lowPowerBusy = true
            if lowPowerChangeFailed { lowPowerChangeFailed = false }
            settings.lowPowerStrategy = preset
            if lowPowerNow != predictedNow { lowPowerNow = predictedNow }
        }
        Task {
            guard confirmLowPowerAdmin() else {
                updateLowPowerAppearance {
                    lowPowerBusy = false
                    settings.lowPowerStrategy = previousStrategy
                    if lowPowerNow != previousNow { lowPowerNow = previousNow }
                }
                return
            }
            let applied = await LowPowerModeController.apply(preset)
            updateLowPowerAppearance {
                lowPowerBusy = false
                if applied {
                    if lowPowerPreset != preset { lowPowerPreset = preset }
                    if lowPowerNow != predictedNow { lowPowerNow = predictedNow }
                } else {
                    settings.lowPowerStrategy = previousStrategy
                    if lowPowerNow != previousNow { lowPowerNow = previousNow }
                    lowPowerChangeFailed = true
                }
            }
            refreshPermissionStatus()
            finishLowPowerChange()
        }
    }

    func toggleLowPowerNow() {
        guard !lowPowerBusy, let lowPowerNow else { return }
        let next = !lowPowerNow
        let external = snapshot.externalConnected
        let armedNow = settings.lowPowerStrategy == nil
        updateLowPowerAppearance {
            lowPowerBusy = true
            if lowPowerChangeFailed { lowPowerChangeFailed = false }
        }
        Task {
            guard confirmLowPowerAdmin() else {
                updateLowPowerAppearance {
                    lowPowerBusy = false
                }
                return
            }
            if armedNow {
                if let live = LowPowerModeController.read() {
                    updateLowPowerAppearance {
                        settings.lowPowerStrategy = live
                    }
                } else {
                    updateLowPowerAppearance {
                        lowPowerBusy = false
                        lowPowerChangeFailed = true
                    }
                    finishLowPowerChange()
                    return
                }
            }
            let applied = await LowPowerModeController.applyActive(on: next, externalConnected: external)
            updateLowPowerAppearance {
                lowPowerBusy = false
                if applied {
                    if self.lowPowerNow != next { self.lowPowerNow = next }
                } else {
                    if armedNow { settings.lowPowerStrategy = nil }
                    lowPowerChangeFailed = true
                }
            }
            refreshPermissionStatus()
            finishLowPowerChange()
        }
    }

    private func refreshLowPowerReading() {
        guard let preset = LowPowerModeController.read() else {
            lowPowerPreset = settings.lowPowerStrategy
            return
        }
        lowPowerPreset = preset
        lowPowerNow = snapshot.externalConnected ? preset.ac : preset.battery
    }

    private func noteExternalPower(_ external: Bool) {
        guard snapshot.hasBattery else { return }
        let previous = armedExternalPower
        armedExternalPower = external
        guard LowPowerModeController.shouldReapplyStrategy(
            previousExternal: previous,
            external: external,
            hasStrategy: settings.lowPowerStrategy != nil
        ) else { return }
        if lowPowerBusy {
            reapplyStrategyWhenIdle = true
            return
        }
        reapplySavedStrategy(external: external)
    }

    private func reapplySavedStrategy(external: Bool) {
        guard let preset = settings.lowPowerStrategy, !lowPowerBusy else { return }
        let previousNow = lowPowerNow
        let predictedNow = external ? preset.ac : preset.battery
        updateLowPowerAppearance {
            lowPowerBusy = true
            if lowPowerChangeFailed { lowPowerChangeFailed = false }
            if lowPowerNow != predictedNow { lowPowerNow = predictedNow }
        }
        Task {
            guard confirmLowPowerAdmin() else {
                updateLowPowerAppearance {
                    lowPowerBusy = false
                    if lowPowerNow != previousNow { lowPowerNow = previousNow }
                }
                return
            }
            let applied = await LowPowerModeController.apply(preset)
            updateLowPowerAppearance {
                lowPowerBusy = false
                if applied {
                    if lowPowerPreset != preset { lowPowerPreset = preset }
                    if lowPowerNow != predictedNow { lowPowerNow = predictedNow }
                } else {
                    if lowPowerNow != previousNow { lowPowerNow = previousNow }
                    lowPowerChangeFailed = true
                }
            }
            refreshPermissionStatus()
            finishLowPowerChange()
        }
    }

    /// Popover updates from a low-power write should not fade. The busy flag is
    /// only a re-entry guard; the section does not observe it.
    private func updateLowPowerAppearance(_ updates: () -> Void) {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        transaction.animation = nil
        withTransaction(transaction, updates)
    }

    private func finishLowPowerChange() {
        guard !lowPowerBusy, reapplyStrategyWhenIdle else { return }
        reapplyStrategyWhenIdle = false
        reapplySavedStrategy(external: snapshot.externalConnected)
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            launchAtLoginEnabled = SMAppService.mainApp.status == .enabled
            launchAtLoginError = nil
        } catch {
            launchAtLoginError = error.localizedDescription
        }
    }

    var isCheckingForUpdates = false

    func setAutomaticUpdateChecking(_ enabled: Bool, checkNow: Bool) {
        settings.automaticallyCheckForUpdates = enabled
        if enabled {
            startUpdateCheckLoop()
            if checkNow {
                checkForUpdates(reason: .userEnabled)
            }
        } else {
            stopAutomaticUpdateChecks()
        }
    }

    func checkForUpdates(reason: UpdateCheckReason) {
        guard !Self.isRunningTests else { return }
        if reason == .manual, isCheckingForUpdates { return }
        let enabled = settings.automaticallyCheckForUpdates
        let version = Self.marketingVersion
        let language = settings.language
        if reason == .manual {
            isCheckingForUpdates = true
        }
        Task { [weak self] in
            guard let self else { return }
            let result = await updateChecker.checkIfNeeded(
                enabled: enabled,
                reason: reason,
                currentVersion: version
            )
            if reason == .manual {
                isCheckingForUpdates = false
            }
            switch result {
            case .skipped:
                return
            case .failed(let failure):
                if reason == .manual {
                    presentCheckNotice(
                        title: Localization.string("update.check.failed", language: language),
                        message: failure.message(language: language),
                        language: language
                    )
                }
            case .current:
                if reason == .manual {
                    presentCheckNotice(
                        title: Localization.string("update.upToDate.title", language: language),
                        message: Localization.string(
                            "update.upToDate.message %@",
                            language: language,
                            version
                        ),
                        language: language
                    )
                }
            case .available(let release):
                if reason != .manual {
                    let deferred = UserDefaults.standard.string(forKey: Self.deferredUpdateKey)
                    guard UpdateCheckPolicy.shouldPresentUpdate(latest: release.tagName, deferred: deferred) else { return }
                }
                presentUpdateAlert(release: release, currentVersion: version, language: language)
            }
        }
    }

    func startAutomaticUpdateChecks() {
        if !launchedAtLogin {
            checkForUpdates(reason: .launch)
        }
        startUpdateCheckLoop()
    }

    private func startUpdateCheckLoop() {
        updateCheckLoop?.cancel()
        updateCheckLoop = Task { [weak self] in
            while !Task.isCancelled {
                let next = UpdateCheckPolicy.nextHourlyCheck(after: Date())
                let delay = max(1, next.timeIntervalSinceNow)
                try? await Task.sleep(for: .seconds(delay))
                guard !Task.isCancelled else { return }
                self?.checkForUpdates(reason: .periodic)
            }
        }
    }

    func stopAutomaticUpdateChecks() {
        updateCheckLoop?.cancel()
        updateCheckLoop = nil
    }

    static var marketingVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
    }

    private static var isRunningTests: Bool {
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    }

    private func presentUpdateAlert(
        release: GitHubLatestRelease,
        currentVersion: String,
        language: AppLanguage
    ) {
        let install = release.updateOffer.map { offer in
            UpdateInstallController(
                offer: offer,
                text: UpdateInstallText(
                    update: Localization.string("update.install.now", language: language),
                    downloadingGitHub: Localization.string("update.install.downloading.github", language: language),
                    downloadingGitee: Localization.string("update.install.downloading.gitee", language: language),
                    installing: Localization.string("update.install.installing", language: language),
                    failed: Localization.string("update.install.failed", language: language)
                )
            )
        }
        let messageKey = install == nil ? "update.available.message %@" : "update.available.installed %@"
        ReleaseNotesPanel.present(
            title: Localization.string(
                "update.available.title %@",
                language: language,
                AppVersion.display(release.tagName)
            ),
            message: Localization.string(messageKey, language: language, currentVersion),
            notes: release.notes.text(for: language),
            primary: Localization.string("update.available.open", language: language),
            secondary: Localization.string("update.available.later", language: language),
            alternate: Localization.string("update.available.gitee", language: language),
            onPrimary: { NSWorkspace.shared.open(release.htmlURL) },
            onAlternate: { NSWorkspace.shared.open(UpdateChecker.giteeReleaseURL(tag: release.tagName)) },
            onLater: { UserDefaults.standard.set(release.tagName, forKey: Self.deferredUpdateKey) },
            install: install,
            automaticTitle: Localization.string("settings.updates.automatic", language: language),
            automaticOn: settings.automaticallyCheckForUpdates,
            onAutomatic: { [weak self] enabled in
                self?.setAutomaticUpdateChecking(enabled, checkNow: false)
            }
        )
    }

    private func presentCheckNotice(title: String, message: String?, language: AppLanguage) {
        ReleaseNotesPanel.present(
            title: title,
            message: message,
            notes: "",
            primary: Localization.string("update.whatsNew.ok", language: language)
        )
    }

    /// Login starts with no window. A first install shows the Quick Start panel.
    /// An update only shows that version's notes. A launch from before the welcome
    /// guide still opens that guide once.
    private func presentStartupUI() {
        guard !Self.isRunningTests else { return }
        if launchedAtLogin {
            // Nobody is at the Mac yet. Remember a first install so the next
            // interactive launch can show Quick Start, then record the version
            // so that later open is not treated as an update.
            if UserDefaults.standard.string(forKey: Self.whatsNewKey) == nil {
                UserDefaults.standard.set(true, forKey: Self.pendingQuickStartKey)
            }
            UserDefaults.standard.set(Self.marketingVersion, forKey: Self.whatsNewKey)
            return
        }
        let storedVersion = UserDefaults.standard.string(forKey: Self.whatsNewKey)
        let quickStartPending = UserDefaults.standard.bool(forKey: Self.pendingQuickStartKey)
        let menuBarPending = UserDefaults.standard.bool(forKey: Self.pendingMenuBarSetupKey)
        switch FirstLaunchPrompt.step(
            storedVersion: storedVersion,
            quickStartPending: quickStartPending,
            menuBarPending: menuBarPending
        ) {
        case .quickStart:
            UserDefaults.standard.set(Self.marketingVersion, forKey: Self.whatsNewKey)
            UserDefaults.standard.set(true, forKey: Self.pendingQuickStartKey)
            presentQuickStart()
            return
        case .menuBar:
            presentMenuBarSetup()
            return
        case .none:
            break
        }
        if !UserDefaults.standard.bool(forKey: Self.welcomeKey) {
            UserDefaults.standard.set(Self.marketingVersion, forKey: Self.whatsNewKey)
            showsWelcomeGuide = true
            DispatchQueue.main.async { [weak self] in
                self?.openSettings()
            }
            return
        }
        presentWhatsNewIfNeeded()
    }

    private func presentQuickStart() {
        let language = settings.language
        DispatchQueue.main.async { [weak self] in
            QuickStartPanel.present(language: language) {
                self?.finishQuickStart()
            }
        }
    }

    /// Skip and 知道了 both mean the first-launch panel has been seen.
    /// The menu-bar step follows on the next turn, after Quick Start has closed.
    private func finishQuickStart() {
        UserDefaults.standard.set(false, forKey: Self.pendingQuickStartKey)
        UserDefaults.standard.set(true, forKey: Self.welcomeKey)
        UserDefaults.standard.set(true, forKey: Self.pendingMenuBarSetupKey)
        DispatchQueue.main.async { [weak self] in
            self?.presentMenuBarSetup()
        }
    }

    private func presentMenuBarSetup() {
        let language = settings.language
        MenuBarSetupPanel.present(language: language) { [weak self] in
            self?.finishMenuBarSetup()
        }
    }

    private func finishMenuBarSetup() {
        UserDefaults.standard.set(false, forKey: Self.pendingMenuBarSetupKey)
    }

    func completeWelcomeGuide() {
        showsWelcomeGuide = false
        UserDefaults.standard.set(true, forKey: Self.welcomeKey)
    }

    func openMenuBarSettings() {
        NSWorkspace.shared.open(LoginLaunch.menuBarSettingsURL)
    }

    /// Shows this version's notes once after an update, including the first launch
    /// of a build that did not record the previous version.
    private func presentWhatsNewIfNeeded() {
        guard !Self.isRunningTests else { return }
        let current = Self.marketingVersion
        let stored = UserDefaults.standard.string(forKey: Self.whatsNewKey)
        guard ReleaseNotes.shouldPresentWhatsNew(stored: stored, current: current) else { return }
        let notes = ReleaseNotes.current.text(for: settings.language)
        UserDefaults.standard.set(current, forKey: Self.whatsNewKey)
        guard !notes.isEmpty else { return }
        DispatchQueue.main.async { [weak self] in
            self?.presentWhatsNewAlert(version: current, notes: notes)
        }
    }

    private func presentWhatsNewAlert(version: String, notes: String) {
        let language = settings.language
        ReleaseNotesPanel.present(
            title: Localization.string(
                "update.whatsNew.title %@",
                language: language,
                version
            ),
            notes: notes,
            primary: Localization.string("update.whatsNew.ok", language: language)
        )
    }

    private static let whatsNewKey = "lastLaunchedMarketingVersion"
    private static let welcomeKey = "didCompleteWelcomeGuide"
    private static let pendingQuickStartKey = "pendingQuickStart"
    private static let pendingMenuBarSetupKey = "pendingMenuBarSetup"
    private static let deferredUpdateKey = "deferredUpdateTag"

    func openSettings() {
        // Accessory (menu-bar-only) apps on macOS 15 often create the window but
        // never surface it. Flip to regular briefly so AppKit will key/activate.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)

        if let settingsWindow {
            settingsWindowOpen = true
            syncMobileMonitoring()
            syncBluetoothMonitoring()
            settingsWindow.makeKeyAndOrderFront(nil)
            settingsWindow.orderFrontRegardless()
            settingsWindow.styleSettingsChrome()
            NotificationCenter.default.post(name: .macPowerReapplySettingsFrame, object: settingsWindow)
            return
        }

        let hosting = NSHostingController(rootView: SettingsView(appState: self))
        // macOS 15 grows this window from intrinsic size but does not shrink it
        // when a shorter tab is selected. SettingsWindowSizer sets the size.
        hosting.sizingOptions = []
        let window = NSWindow(contentViewController: hosting)
        // SwiftUI lays out under the title bar and leaves the strip by hand, so the
        // safe area cannot move the tabs. Like System Settings, the strip is a tall
        // unified toolbar (empty) that the sidebar runs up into, with the page
        // title drawn by SettingsView. It can be transparent now that every page
        // shares one window height: the black flash on macOS 27 came from the
        // window growing for a taller tab.
        window.styleMask = [.titled, .closable, .fullSizeContentView]
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.title = ""
        window.titlebarSeparatorStyle = .none
        let toolbar = NSToolbar(identifier: "MacPowerSettings")
        toolbar.allowsUserCustomization = false
        toolbar.displayMode = .iconOnly
        window.toolbar = toolbar
        window.toolbarStyle = .unified
        window.backgroundColor = .windowBackgroundColor
        window.isReleasedWhenClosed = false

        // Sequoia lays out hosting controllers lazily. Give the view a real size
        // so it can measure, then let SettingsWindowSizer replace it before show.
        // A flexible root reports the proposed height from sizeThatFits, which
        // would open the window far too tall.
        window.setContentSize(NSSize(width: SettingsColumn.width, height: SettingsColumn.preferredHeight))
        if #available(macOS 15.0, *) {
            window.updateConstraintsIfNeeded()
        }
        window.layoutIfNeeded()
        hosting.view.layoutSubtreeIfNeeded()
        window.center()
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
        // macOS 15 only reserves the title bar once the window is on screen.
        // Re-measure now so the title is not drawn through the tabs on first open.
        window.layoutIfNeeded()
        hosting.view.layoutSubtreeIfNeeded()
        NotificationCenter.default.post(name: .macPowerReapplySettingsFrame, object: window)
        window.styleSettingsChrome()
        settingsWindow = window
        settingsWindowOpen = true
        syncMobileMonitoring()
        syncBluetoothMonitoring()
        observeSettingsWindowClose(window)
    }

    private func observeSettingsWindowClose(_ window: NSWindow) {
        if let settingsCloseObserver {
            NotificationCenter.default.removeObserver(settingsCloseObserver)
        }
        settingsCloseObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification,
            object: window,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.handleSettingsWindowClosed()
            }
        }
    }

    private func handleSettingsWindowClosed() {
        settingsWindowOpen = false
        syncMobileMonitoring()
        syncBluetoothMonitoring()
        // Return to menu-bar-only once settings is gone.
        NSApp.setActivationPolicy(.accessory)
    }

    func refreshLocalizedChrome() {
        settingsWindow?.title = ""
        onLanguageChange?()
    }

    func menuBarPaint(appearance: NSAppearance) -> MenuBarIconPaint {
        settings.menuBarTint.iconPaint(
            percent: snapshot.percent,
            flowMode: snapshot.flowMode,
            appearance: appearance,
            lowPowerOn: ProcessInfo.processInfo.isLowPowerModeEnabled,
            mode: settings.menuBarLowPowerIcon,
            sharePercent: settings.menuBarLowPowerShare,
            basis: settings.menuBarLowPowerBasis,
            side: settings.menuBarLowPowerSide
        )
    }

    func menuBarFill(appearance: NSAppearance) -> MenuBarResolvedFill {
        menuBarPaint(appearance: appearance).fill
    }
}

/// `kAEOpenApplication` carries `keyAELaunchedAsLogInItem` when login starts the app.
enum LoginLaunch {
    static let menuBarSettingsURL = URL(string: "x-apple.systempreferences:com.apple.ControlCenter-Settings.extension")!
    static let bluetoothSettingsURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Bluetooth")!

    static func isCurrent() -> Bool {
        isLoginLaunch(NSAppleEventManager.shared().currentAppleEvent)
    }

    static func isLoginLaunch(_ event: NSAppleEventDescriptor?) -> Bool {
        guard let event else { return false }
        guard event.eventID == kAEOpenApplication else { return false }
        if meansYes(event.paramDescriptor(forKeyword: keyAELaunchedAsLogInItem)) {
            return true
        }
        let nested = event.paramDescriptor(forKeyword: keyAEPropData)?
            .paramDescriptor(forKeyword: keyAELaunchedAsLogInItem)
        return meansYes(nested)
    }

    private static func meansYes(_ descriptor: NSAppleEventDescriptor?) -> Bool {
        guard let descriptor else { return false }
        switch descriptor.descriptorType {
        case typeTrue:
            return true
        case typeFalse:
            return false
        case typeBoolean:
            return descriptor.booleanValue
        case typeEnumerated, typeSInt16, typeSInt32, typeUInt32:
            return descriptor.int32Value == Int32(bitPattern: UInt32(kAEYes))
        default:
            return descriptor.booleanValue
        }
    }
}

/// A short explanation before a system password or permission dialog.
enum PermissionExplanation {
    @MainActor
    static func confirm(title: String, message: String, confirm: String, cancel: String) -> Bool {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: confirm)
        alert.addButton(withTitle: cancel)
        return alert.runModal() == .alertFirstButtonReturn
    }
}
