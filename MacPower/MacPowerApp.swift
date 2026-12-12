import AppKit
import SwiftUI

@main
struct MacPowerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        Settings {
            EmptyView()
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var appState: AppState?
    private var statusItemController: StatusItemController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        #if DEBUG
        if ReadmeAssetCapture.startIfNeeded() { return }
        #endif
        NSApp.setActivationPolicy(.accessory)
        let state = AppState()
        appState = state
        BluetoothAccessoryChargingReader.prepareSession()
        statusItemController = StatusItemController(appState: state)
        state.onLanguageChange = { [weak statusItemController] in
            statusItemController?.applyLocalization()
        }
        state.onPopoverChromeChange = { [weak statusItemController] in
            statusItemController?.applyArrowVisibility()
        }
        state.onPopoverLayoutChange = { [weak statusItemController] in
            statusItemController?.adoptPopoverLayoutIfNeeded()
        }
        state.onMenuBarNeedsRefresh = { [weak statusItemController] in
            statusItemController?.refreshIcon()
        }
        statusItemController?.refreshIcon(force: true)
        // One Bluetooth pass before the first panel open, so rings do not pop in later.
        Task { await state.refreshBluetoothNow() }
    }

    func applicationWillTerminate(_ notification: Notification) {
        appState?.stopAutomaticUpdateChecks()
        appState?.telemetry.stop()
        appState?.metricsService.stop()
    }
}

/// Only fields that actually change the menu-bar glyph. Watts jitter must not redraw it.
struct MenuBarIconKey: Equatable {
    var percent: Int
    var flowMode: EnergyFlowMode
    var lowPowerMode: Bool
    var outlined: Bool
    var digits: MenuBarDigitPlacement
    var tint: MenuBarTintScheme
    var showChargeGlyphs: Bool
    var lowPowerIcon: MenuBarLowPowerIconMode
    var lowPowerShare: Int
    var lowPowerBasis: MenuBarLowPowerShareBasis
    var lowPowerSide: MenuBarLowPowerShareSide
    var language: AppLanguage

    @MainActor
    init(_ state: AppState) {
        percent = Int(state.snapshot.percent.rounded(.towardZero))
        flowMode = state.snapshot.flowMode
        lowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled
        outlined = state.settings.iconOutlined
        digits = state.settings.digitPlacement
        tint = state.settings.menuBarTint
        showChargeGlyphs = state.settings.showChargeGlyphs
        lowPowerIcon = state.settings.menuBarLowPowerIcon
        lowPowerShare = state.settings.menuBarLowPowerShare
        lowPowerBasis = state.settings.menuBarLowPowerBasis
        lowPowerSide = state.settings.menuBarLowPowerSide
        language = state.settings.language
    }
}

