import AppKit
import SwiftUI

enum ReleaseNotesPanel {
    @MainActor
    private static var visibleWindows: [NSWindow] = []
    /// Set when this panel promotes a menu-bar-only app so the card can appear.
    /// Restored after the last card closes, unless another main window is open.
    @MainActor
    private static var restoreAccessoryWhenIdle = false

    @MainActor
    static func present(
        title: String,
        message: String? = nil,
        notes: String,
        primary: String,
        secondary: String? = nil,
        alternate: String? = nil,
        onPrimary: @escaping () -> Void = {},
        onAlternate: @escaping () -> Void = {},
        onLater: @escaping () -> Void = {},
        install: UpdateInstallController? = nil,
        automaticTitle: String? = nil,
        automaticOn: Bool = true,
        onAutomatic: @escaping (Bool) -> Void = { _ in }
    ) {
        let dismiss = ReleaseNotesDismissBox()
        let hosting = NSHostingView(rootView: ReleaseNotesCard(
            title: title,
            message: message,
            items: ReleaseNotes.paragraphs(in: notes),
            primary: primary,
            secondary: secondary,
            alternate: alternate,
            dismiss: dismiss,
            install: install,
            automaticTitle: automaticTitle,
            automaticOn: automaticOn,
            onAutomatic: onAutomatic
        ))
        let window = ReleaseNotesWindow(
            contentRect: NSRect(x: 0, y: 0, width: 460, height: 360),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.contentView = hosting
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true
        window.level = .normal
        window.isMovableByWindowBackground = true
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.layoutIfNeeded()
        hosting.layoutSubtreeIfNeeded()
        let fitted = hosting.fittingSize
        let screenHeight = window.screen?.visibleFrame.height ?? NSScreen.main?.visibleFrame.height ?? 800
        let size = NSSize(
            width: 460,
            height: min(max(fitted.height, 120), screenHeight - 48)
        )
        window.setContentSize(size)
        hosting.wantsLayer = true
        hosting.layer?.cornerRadius = 16
        hosting.layer?.masksToBounds = true
        dismiss.window = window
        dismiss.onPrimary = onPrimary
        dismiss.onAlternate = onAlternate
        dismiss.onLater = onLater
        dismiss.onDismissed = { [weak window] in
            guard let window else { return }
            ReleaseNotesPanel.drop(window)
        }
        dismiss.resize = { [weak hosting, weak window] in
            guard let hosting, let window else { return }
            hosting.layoutSubtreeIfNeeded()
            let fitted = hosting.fittingSize
            let screenHeight = window.screen?.visibleFrame.height ?? NSScreen.main?.visibleFrame.height ?? 800
            window.setContentSize(NSSize(
                width: 460,
                height: min(max(fitted.height, 120), screenHeight - 48)
            ))
        }
        install?.onInstalled = { dismiss.installedAndQuit() }

        if NSApp.activationPolicy() == .accessory {
            restoreAccessoryWhenIdle = true
            NSApp.setActivationPolicy(.regular)
        }
        NSApp.activate(ignoringOtherApps: true)
        window.center()
        window.invalidateShadow()
        visibleWindows.append(window)
        window.makeKeyAndOrderFront(nil)
    }

    @MainActor
    private static func drop(_ window: NSWindow) {
        visibleWindows.removeAll { $0 === window }
        guard visibleWindows.isEmpty, restoreAccessoryWhenIdle else { return }
        let keepsRegular = NSApp.windows.contains { other in
            guard other !== window, other.isVisible else { return false }
            return other.canBecomeMain
        }
        guard !keepsRegular else { return }
        restoreAccessoryWhenIdle = false
        NSApp.setActivationPolicy(.accessory)
    }
}

private final class ReleaseNotesWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

private final class ReleaseNotesDismissBox {
    weak var window: NSWindow?
    var onPrimary: () -> Void = {}
    var onAlternate: () -> Void = {}
    var onLater: () -> Void = {}
    var onDismissed: () -> Void = {}
    var resize: (() -> Void)?
    private var closed = false

    func confirm() { finish(onPrimary) }
    func chooseAlternate() { finish(onAlternate) }
    func dismiss() { finish(onLater) }
    func installedAndQuit() {
        guard !closed else { return }
        closed = true
        window?.orderOut(nil)
        window = nil
        onDismissed()
        NSApp.terminate(nil)
    }

    private func finish(_ action: () -> Void) {
        guard !closed else { return }
        closed = true
        window?.orderOut(nil)
        window = nil
        onDismissed()
        action()
    }
}

private struct ReleaseNotesCard: View {
    let title: String
    let message: String?
    let items: [String]
    let primary: String
    let secondary: String?
    let alternate: String?
    let dismiss: ReleaseNotesDismissBox
    let install: UpdateInstallController?
    let automaticTitle: String?
    @State private var automaticOn: Bool
    let onAutomatic: (Bool) -> Void

    init(
        title: String,
        message: String?,
        items: [String],
        primary: String,
        secondary: String?,
        alternate: String?,
        dismiss: ReleaseNotesDismissBox,
        install: UpdateInstallController?,
        automaticTitle: String?,
        automaticOn: Bool,
        onAutomatic: @escaping (Bool) -> Void
    ) {
        self.title = title
        self.message = message
        self.items = items
        self.primary = primary
        self.secondary = secondary
        self.alternate = alternate
        self.dismiss = dismiss
        self.install = install
        self.automaticTitle = automaticTitle
        self.onAutomatic = onAutomatic
        _automaticOn = State(initialValue: automaticOn)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            header
            if !items.isEmpty {
                notes
            }
            if let automaticTitle {
                Toggle(automaticTitle, isOn: $automaticOn)
                    .onChange(of: automaticOn) { _, enabled in
                        onAutomatic(enabled)
                    }
            }
            buttons
        }
        .padding(20)
        .frame(width: 460)
        .fixedSize(horizontal: true, vertical: true)
        .background(Color(nsColor: .windowBackgroundColor))
        .onExitCommand {
            if install?.phase != .installing {
                close()
            }
        }
        .onChange(of: install?.phase) { _, _ in
            DispatchQueue.main.async { dismiss.resize?() }
        }
    }

    private func close() {
        install?.cancel()
        dismiss.dismiss()
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 40, height: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
                if let message, !message.isEmpty {
                    Text(message)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    private var notes: some View {
        let rows = VStack(alignment: .leading, spacing: 12) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                HStack(alignment: .top, spacing: 10) {
                    Circle()
                        .fill(Color.accentColor)
                        .frame(width: 6, height: 6)
                        .padding(.top, 6)
                    Text(item)
                        .font(.system(size: 13))
                        .lineSpacing(3)
                        .foregroundStyle(.primary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        if items.count > 7 {
            ScrollView { rows }
                .frame(height: 300)
        } else {
            rows
        }
    }

    @ViewBuilder
    private var buttons: some View {
        if let install {
            installButtons(install)
        } else {
            linkButtons
        }
    }

    private var linkButtons: some View {
        HStack(spacing: 8) {
            Spacer(minLength: 0)
            if let secondary {
                Button(secondary) { dismiss.dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            Button(primary) { dismiss.confirm() }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
            if let alternate {
                Button(alternate) { dismiss.chooseAlternate() }
            }
        }
        .controlSize(.large)
    }

    private func installButtons(_ install: UpdateInstallController) -> some View {
        UpdateInstallBar(
            install: install,
            laterTitle: secondary,
            primaryTitle: primary,
            alternateTitle: alternate,
            onLater: close,
            onPrimary: { dismiss.confirm() },
            onAlternate: { dismiss.chooseAlternate() },
            onLayout: { dismiss.resize?() }
        )
        .frame(maxWidth: .infinity, alignment: .trailing)
    }
}

/// AppKit buttons and a progress bar, so download progress keeps painting
/// on the normal update window.
private struct UpdateInstallBar: NSViewRepresentable {
    var install: UpdateInstallController
    var laterTitle: String?
    var primaryTitle: String
    var alternateTitle: String?
    var onLater: () -> Void
    var onPrimary: () -> Void
    var onAlternate: () -> Void
    var onLayout: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> NSStackView {
        let column = NSStackView()
        column.orientation = .vertical
        column.alignment = .trailing
        column.spacing = 8
        context.coordinator.build(in: column)
        return column
    }

    func updateNSView(_ column: NSStackView, context: Context) {
        context.coordinator.parent = self
        context.coordinator.sync()
    }

    static func dismantleNSView(_ nsView: NSStackView, coordinator: Coordinator) {
        coordinator.timer?.invalidate()
    }

    @MainActor
    final class Coordinator: NSObject {
        var parent: UpdateInstallBar
        var column: NSStackView?
        var status: NSTextField?
        var progressRow: NSStackView?
        var row: NSStackView?
        var laterButton: NSButton?
        var progress: NSProgressIndicator?
        var percentLabel: NSTextField?
        var updateButton: NSButton?
        var primaryButton: NSButton?
        var alternateButton: NSButton?
        var timer: Timer?
        var lastPhase: UpdateInstallController.Phase?

        init(_ parent: UpdateInstallBar) {
            self.parent = parent
        }

        func build(in column: NSStackView) {
            self.column = column
            column.alignment = .leading
            column.translatesAutoresizingMaskIntoConstraints = false
            column.widthAnchor.constraint(equalToConstant: 420).isActive = true

            let status = NSTextField(wrappingLabelWithString: "")
            status.font = .systemFont(ofSize: 12)
            status.textColor = .secondaryLabelColor
            status.alignment = .left
            status.maximumNumberOfLines = 2
            status.preferredMaxLayoutWidth = 420
            status.isHidden = true
            column.addArrangedSubview(status)
            self.status = status

            let progressRow = NSStackView()
            progressRow.orientation = .horizontal
            progressRow.alignment = .centerY
            progressRow.spacing = 8
            progressRow.isHidden = true
            column.addArrangedSubview(progressRow)
            self.progressRow = progressRow

            let bar = NSProgressIndicator()
            bar.style = .bar
            bar.controlSize = .regular
            bar.minValue = 0
            bar.maxValue = 1
            bar.isIndeterminate = true
            bar.usesThreadedAnimation = true
            bar.translatesAutoresizingMaskIntoConstraints = false
            bar.setContentHuggingPriority(.defaultLow, for: .horizontal)
            bar.widthAnchor.constraint(greaterThanOrEqualToConstant: 280).isActive = true
            progressRow.addArrangedSubview(bar)
            progress = bar

            let percent = NSTextField(labelWithString: "")
            percent.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
            percent.textColor = .secondaryLabelColor
            percent.alignment = .right
            percent.translatesAutoresizingMaskIntoConstraints = false
            percent.setContentHuggingPriority(.required, for: .horizontal)
            percent.setContentCompressionResistancePriority(.required, for: .horizontal)
            progressRow.addArrangedSubview(percent)
            percentLabel = percent

            let row = NSStackView()
            row.orientation = .horizontal
            row.alignment = .centerY
            row.spacing = 8
            column.addArrangedSubview(row)
            self.row = row

            let spacer = NSView()
            spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
            row.addArrangedSubview(spacer)

            if parent.laterTitle != nil {
                let later = button(parent.laterTitle ?? "", action: #selector(laterClicked), key: "\u{1b}")
                row.addArrangedSubview(later)
                laterButton = later
            }

            let update = button(parent.install.text.update, action: #selector(updateClicked), key: "\r")
            row.addArrangedSubview(update)
            updateButton = update

            let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.sync()
                }
            }
            RunLoop.main.add(timer, forMode: .common)
            RunLoop.main.add(timer, forMode: .modalPanel)
            self.timer = timer
            sync()
        }

        func button(_ title: String, action: Selector, key: String) -> NSButton {
            let button = NSButton(title: title, target: self, action: action)
            button.bezelStyle = .rounded
            button.controlSize = .large
            button.keyEquivalent = key
            return button
        }

        @objc func updateClicked() {
            parent.install.start()
            sync()
        }

        @objc func laterClicked() {
            parent.onLater()
        }

        @objc func primaryClicked() {
            parent.onPrimary()
        }

        @objc func alternateClicked() {
            parent.onAlternate()
        }

        func sync() {
            let install = parent.install
            let busy = install.phase != .ready && install.phase != .failed
            let text = install.statusText
            status?.stringValue = text
            status?.isHidden = text.isEmpty
            updateButton?.title = install.text.update
            updateButton?.isEnabled = !busy
            laterButton?.isEnabled = install.phase != .installing

            progressRow?.isHidden = !busy
            if busy {
                if let fraction = install.fraction {
                    progress?.isIndeterminate = false
                    progress?.doubleValue = fraction
                    progress?.stopAnimation(nil)
                    percentLabel?.stringValue = install.progressDetail
                } else if progress?.isIndeterminate != true {
                    progress?.isIndeterminate = true
                    progress?.startAnimation(nil)
                    percentLabel?.stringValue = install.progressDetail
                } else {
                    progress?.startAnimation(nil)
                    percentLabel?.stringValue = install.progressDetail
                }
            } else {
                progress?.stopAnimation(nil)
                percentLabel?.stringValue = ""
            }

            if case .failed = install.phase {
                if primaryButton == nil, let row {
                    let primary = button(parent.primaryTitle, action: #selector(primaryClicked), key: "")
                    row.addArrangedSubview(primary)
                    primaryButton = primary
                    if let alternateTitle = parent.alternateTitle {
                        let alternate = button(alternateTitle, action: #selector(alternateClicked), key: "")
                        row.addArrangedSubview(alternate)
                        alternateButton = alternate
                    }
                }
            }

            if install.phase != lastPhase {
                let previous = lastPhase
                lastPhase = install.phase
                if previous != nil {
                    DispatchQueue.main.async { [weak self] in
                        self?.parent.onLayout()
                    }
                }
            }
        }
    }
}

/// The first-launch Quick Start page. Skip and 知道了 both dismiss it.
enum QuickStartPanel {
    @MainActor private static var window: NSWindow?
    @MainActor private static var restoreAccessoryWhenIdle = false

    @MainActor
    static func present(language: AppLanguage, onDismiss: @escaping () -> Void) {
        guard window == nil else { return }
        let box = QuickStartDismissBox()
        let hosting = NSHostingView(rootView: QuickStartLaunchView(language: language, dismiss: box))
        let screenHeight = NSScreen.main?.visibleFrame.height ?? 900
        hosting.layoutSubtreeIfNeeded()
        let fitted = hosting.fittingSize
        let height = min(max(fitted.height, 440), screenHeight - 48)
        let panel = ReleaseNotesWindow(
            contentRect: NSRect(x: 0, y: 0, width: QuickStartMetrics.width, height: height),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        panel.contentView = hosting
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .normal
        panel.isMovableByWindowBackground = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.setContentSize(NSSize(width: QuickStartMetrics.width, height: height))
        hosting.sizingOptions = []
        hosting.wantsLayer = true
        hosting.layer?.cornerRadius = 16
        hosting.layer?.masksToBounds = true
        box.window = panel
        box.onDismiss = {
            window = nil
            onDismiss()
            restoreAccessoryIfIdle()
        }
        if NSApp.activationPolicy() == .accessory {
            restoreAccessoryWhenIdle = true
            NSApp.setActivationPolicy(.regular)
        }
        NSApp.activate(ignoringOtherApps: true)
        panel.center()
        panel.invalidateShadow()
        window = panel
        panel.makeKeyAndOrderFront(nil)
    }

    @MainActor
    private static func restoreAccessoryIfIdle() {
        guard restoreAccessoryWhenIdle else { return }
        let keepsRegular = NSApp.windows.contains { other in
            other.isVisible && other.canBecomeMain
        }
        guard !keepsRegular else { return }
        restoreAccessoryWhenIdle = false
        NSApp.setActivationPolicy(.accessory)
    }
}

/// After Quick Start, ask the person to keep MacPower in the menu bar and hide the system battery.
enum MenuBarSetupPanel {
    @MainActor private static var window: NSWindow?
    @MainActor private static var restoreAccessoryWhenIdle = false

    @MainActor
    static func present(language: AppLanguage, onDismiss: @escaping () -> Void) {
        guard window == nil else { return }
        let box = QuickStartDismissBox()
        let hosting = NSHostingView(rootView: MenuBarSetupLaunchView(language: language, dismiss: box))
        hosting.layoutSubtreeIfNeeded()
        let fitted = hosting.fittingSize
        let screenHeight = NSScreen.main?.visibleFrame.height ?? 900
        let height = min(max(fitted.height, 280), screenHeight - 48)
        let panel = ReleaseNotesWindow(
            contentRect: NSRect(x: 0, y: 0, width: QuickStartMetrics.width, height: height),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        panel.contentView = hosting
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .normal
        panel.isMovableByWindowBackground = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.setContentSize(NSSize(width: QuickStartMetrics.width, height: height))
        hosting.sizingOptions = []
        hosting.wantsLayer = true
        hosting.layer?.cornerRadius = 16
        hosting.layer?.masksToBounds = true
        box.window = panel
        box.onDismiss = {
            window = nil
            onDismiss()
            restoreAccessoryIfIdle()
        }
        if NSApp.activationPolicy() == .accessory {
            restoreAccessoryWhenIdle = true
            NSApp.setActivationPolicy(.regular)
        }
        NSApp.activate(ignoringOtherApps: true)
        panel.center()
        panel.invalidateShadow()
        window = panel
        panel.makeKeyAndOrderFront(nil)
    }

    @MainActor
    private static func restoreAccessoryIfIdle() {
        guard restoreAccessoryWhenIdle else { return }
        let keepsRegular = NSApp.windows.contains { other in
            other.isVisible && other.canBecomeMain
        }
        guard !keepsRegular else { return }
        restoreAccessoryWhenIdle = false
        NSApp.setActivationPolicy(.accessory)
    }
}

private struct MenuBarSetupLaunchView: View {
    var language: AppLanguage
    var dismiss: QuickStartDismissBox

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(Localization.string("permission.menuBar.title", language: language))
                .font(.system(size: 26, weight: .bold))
            Text(Localization.string("welcome.icon.body", language: language))
                .font(.body)
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Button(Localization.string("welcome.icon.button", language: language)) {
                    NSWorkspace.shared.open(LoginLaunch.menuBarSettingsURL)
                }
                Spacer(minLength: 8)
                Button(Localization.string("quickStart.skip", language: language)) {
                    dismiss.close()
                }
                .keyboardShortcut(.cancelAction)
                Button {
                    dismiss.close()
                } label: {
                    Text(Localization.string("welcome.done", language: language))
                        .frame(minWidth: QuickStartMetrics.primaryButtonMinWidth)
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
            }
            .controlSize(.large)
        }
        .padding(.horizontal, QuickStartMetrics.horizontalPadding)
        .padding(.vertical, 24)
        .frame(width: QuickStartMetrics.width, alignment: .topLeading)
        .fixedSize(horizontal: true, vertical: true)
        .background(Color(nsColor: .windowBackgroundColor))
        .onExitCommand { dismiss.close() }
    }
}

private final class QuickStartDismissBox {
    weak var window: NSWindow?
    var onDismiss: () -> Void = {}
    private var closed = false

    func close() {
        guard !closed else { return }
        closed = true
        window?.orderOut(nil)
        window = nil
        onDismiss()
    }
}

private enum QuickStartMetrics {
    /// Compact enough that the centered preview and left-aligned text share one visual column.
    static let width: CGFloat = 480
    /// Horizontal margin inside the first-launch window.
    static let horizontalPadding: CGFloat = 36
    /// Fixed height for the visual preview stage inside every page.
    static let previewHeight: CGFloat = 190
    /// Fixed total page content height so the bottom buttons never move.
    static let cardHeight: CGFloat = 326
    /// Consistent trailing button width so Skip never shifts horizontally when Next becomes Done.
    static let primaryButtonMinWidth: CGFloat = 84
}

/// One card at a time, shared by Settings and the first-launch window.
/// Pass `onFinish` for the first-launch window so Skip and Done can close it.
struct QuickStartBook: View {
    var language: AppLanguage
    var onFinish: (() -> Void)? = nil

    @State private var index = 0

    private var pages: [QuickStartChapter] { Array(QuickStartChapter.allCases) }

    var body: some View {
        let page = pages[index]
        let last = index == pages.count - 1
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    ForEach(pages.indices, id: \.self) { pageIndex in
                        Button {
                            turn(to: pageIndex)
                        } label: {
                            Capsule()
                                .fill(pageIndex == index ? Color.accentColor : Color.primary.opacity(0.18))
                                .frame(width: pageIndex == index ? 18 : 6, height: 6)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Localization.string(
                            "tutorial.pageOf %lld %lld",
                            language: language,
                            pageIndex + 1,
                            pages.count
                        ))
                    }
                }
                Spacer(minLength: 8)
                Text(Localization.string(
                    "tutorial.pageOf %lld %lld",
                    language: language,
                    index + 1,
                    pages.count
                ))
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .monospacedDigit()
            }

            QuickStartTopicCard(
                chapter: page,
                language: language,
                title: Localization.string(page.titleKey, language: language),
                points: page.pointKeys.map { Localization.string($0, language: language) }
            )

            HStack(spacing: 8) {
                Button(Localization.string("tutorial.previous", language: language)) {
                    turn(to: index - 1)
                }
                .disabled(index == 0)
                .keyboardShortcut(.leftArrow, modifiers: [])

                Spacer(minLength: 8)

                if let onFinish {
                    Button(Localization.string("quickStart.skip", language: language)) {
                        onFinish()
                    }
                    .keyboardShortcut(.cancelAction)
                }
                if last, let onFinish {
                    Button {
                        onFinish()
                    } label: {
                        Text(Localization.string("welcome.done", language: language))
                            .frame(minWidth: QuickStartMetrics.primaryButtonMinWidth)
                    }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
                } else {
                    Button {
                        turn(to: index + 1)
                    } label: {
                        Text(Localization.string("tutorial.next", language: language))
                            .frame(minWidth: QuickStartMetrics.primaryButtonMinWidth)
                    }
                    .disabled(last)
                    .modifier(QuickStartAdvanceShortcut(active: !last))
                    .buttonStyle(.borderedProminent)
                }
            }
            .controlSize(.large)
        }
    }

    private func turn(to newIndex: Int) {
        guard pages.indices.contains(newIndex) else { return }
        index = newIndex
    }
}

/// Return moves to the next card. A disabled Next on the last settings page
/// must not keep the shortcut, or it swallows the key.
private struct QuickStartAdvanceShortcut: ViewModifier {
    var active: Bool

    func body(content: Content) -> some View {
        if active {
            content.keyboardShortcut(.defaultAction)
        } else {
            content
        }
    }
}

/// One topic: a live UI preview, a large title, and a short bullet list.
struct QuickStartTopicCard: View {
    var chapter: QuickStartChapter
    var language: AppLanguage
    var title: String
    var points: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            QuickStartIllustration(chapter: chapter, language: language)
                .frame(maxWidth: .infinity)
                .frame(height: QuickStartMetrics.previewHeight)
                .clipped()
                .allowsHitTesting(false)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 10) {
                Text(title)
                    .font(.system(size: 19, weight: .bold))
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                VStack(alignment: .leading, spacing: 7) {
                    ForEach(Array(points.enumerated()), id: \.offset) { _, point in
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Text("•")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(.secondary)
                                .frame(width: 12, alignment: .center)
                            Text(point)
                                .font(.system(size: 13))
                                .foregroundStyle(.primary)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
            }

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity)
        .frame(height: QuickStartMetrics.cardHeight, alignment: .topLeading)
    }
}

/// Real MacPower UI previews for each Quick Start card, rendered live so they
/// match the user's light/dark appearance and language.
private struct QuickStartIllustration: View {
    var chapter: QuickStartChapter
    var language: AppLanguage
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        switch chapter {
        case .purpose:
            purposePreview
        case .customize:
            customizePreview
        case .devices:
            devicesPreview
        case .accessories:
            accessoriesPreview
        }
    }

    /// Page 1: Mini popover showing Battery, CPU, GPU, Memory, Network rings + live Energy Flow.
    private var purposePreview: some View {
        let tint = RingTintSettings.semantic
        let icons = RingIconSettings.classic
        let battery = tint.scheme(for: .battery).colors(percent: 86)
        let cpu = tint.scheme(for: .cpu).colors(percent: 28)
        let gpu = tint.scheme(for: .gpu).colors(percent: 41)
        let memory = tint.scheme(for: .memory).colors(percent: 64)
        let downColor = tint.scheme(forSegment: .download).colors(percent: 62).left
        let upColor = tint.scheme(forSegment: .upload).colors(percent: 38).left
        let snapshot = PowerSnapshot(
            hasBattery: true,
            percent: 86,
            isCharging: true,
            externalConnected: true,
            fullyCharged: false,
            adapterCeilingWatts: 70,
            adapterInWatts: 48,
            systemLoadWatts: 14,
            batteryWatts: 34,
            remainingCapacityWh: 58,
            missingCapacityWh: 9,
            systemTimeToEmptyMinutes: nil,
            systemTimeToFullMinutes: 28,
            timeToEmptyMinutes: nil,
            timeToFullMinutes: 28,
            flowMode: .charging
        )
        return VStack(spacing: 8) {
            HStack(alignment: .top, spacing: 6) {
                StatusRingView(
                    percent: 86,
                    fillLeft: battery.left,
                    fillRight: battery.right,
                    caption: "86%",
                    title: Localization.string(RingKind.battery.localizationKey, language: language),
                    accessibilityName: "",
                    glyph: icons.slot(for: RingKind.battery),
                    chargeMarks: RingChargeMark.placed([battery.left])
                )
                .frame(width: 72)

                StatusRingView(
                    percent: 28,
                    fillLeft: cpu.left,
                    fillRight: cpu.right,
                    caption: "28%",
                    title: Localization.string(RingKind.cpu.localizationKey, language: language),
                    accessibilityName: "",
                    glyph: icons.slot(for: RingKind.cpu)
                )
                .frame(width: 72)

                StatusRingView(
                    percent: 41,
                    fillLeft: gpu.left,
                    fillRight: gpu.right,
                    caption: "41%",
                    title: Localization.string(RingKind.gpu.localizationKey, language: language),
                    accessibilityName: "",
                    glyph: icons.slot(for: RingKind.gpu)
                )
                .frame(width: 72)

                StatusRingView(
                    percent: 64,
                    fillLeft: memory.left,
                    fillRight: memory.right,
                    caption: "64%",
                    title: Localization.string(RingKind.memory.localizationKey, language: language),
                    accessibilityName: "",
                    glyph: icons.slot(for: RingKind.memory)
                )
                .frame(width: 72)

                SpeedPairRingView(
                    downloadProgress: 0.62,
                    uploadProgress: 0.34,
                    downloadCaption: "2.4 MB/s",
                    uploadCaption: "420 KB/s",
                    accessibilityValue: "",
                    downloadColor: downColor,
                    uploadColor: upColor
                )
                .frame(width: 72)
            }

            EnergyFlowView(
                snapshot: snapshot,
                theme: AppTheme.resolved(palette: .system, colorScheme: colorScheme),
                flowTint: .semantic,
                isAnimating: false,
                motion: .particles,
                pulseFlowIcons: false,
                language: language,
                showsFooter: false
            )
            .frame(width: 372)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(
            Color(nsColor: .windowBackgroundColor).opacity(0.88),
            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.5)
        }
        .scaleEffect(0.78)
    }

    /// Page 2: Customized menu bar battery icons + colorful ring themes.
    private var customizePreview: some View {
        let icons = RingIconSettings.classic
        return VStack(spacing: 14) {
            HStack(spacing: 18) {
                menuBarSample(percent: 92, flowMode: .charging, style: .systemPercentInside, swatch: .systemGreen)
                menuBarSample(percent: 68, flowMode: .discharging, style: .classicBeside, swatch: .custom(red: 0.18, green: 0.72, blue: 0.96))
                menuBarSample(percent: 45, flowMode: .adapterHold, style: .outlinePercentInside, swatch: .systemOrange)
                menuBarSample(percent: 82, flowMode: .charging, style: .systemPercentInside, swatch: .custom(red: 0.68, green: 0.36, blue: 0.94))
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 10)
            .background(
                Color(nsColor: .windowBackgroundColor).opacity(0.85),
                in: Capsule()
            )
            .overlay {
                Capsule()
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
            }

            HStack(alignment: .top, spacing: 18) {
                StatusRingView(
                    percent: 88,
                    fillLeft: Color(red: 0.20, green: 0.80, blue: 0.45),
                    fillRight: Color(red: 0.14, green: 0.72, blue: 0.68),
                    caption: "88%",
                    accessibilityName: "",
                    glyph: icons.slot(for: RingKind.battery)
                )
                .frame(width: 72)

                StatusRingView(
                    percent: 54,
                    fillLeft: Color(red: 0.22, green: 0.56, blue: 0.98),
                    fillRight: Color(red: 0.44, green: 0.38, blue: 0.96),
                    caption: "54%",
                    accessibilityName: "",
                    glyph: icons.slot(for: RingKind.cpu)
                )
                .frame(width: 72)

                StatusRingView(
                    percent: 72,
                    fillLeft: Color(red: 0.98, green: 0.58, blue: 0.16),
                    fillRight: Color(red: 0.96, green: 0.34, blue: 0.36),
                    caption: "72%",
                    accessibilityName: "",
                    glyph: icons.slot(for: RingKind.gpu)
                )
                .frame(width: 72)

                StatusRingView(
                    percent: 63,
                    fillLeft: Color(red: 0.82, green: 0.36, blue: 0.92),
                    fillRight: Color(red: 0.96, green: 0.38, blue: 0.62),
                    caption: "63%",
                    accessibilityName: "",
                    glyph: icons.slot(for: RingKind.memory)
                )
                .frame(width: 72)
            }
        }
        .id(colorScheme)
    }

    /// Page 3: iPhone, Apple Watch, and iPad battery rings + cable-to-Wi-Fi visual cue.
    private var devicesPreview: some View {
        let green = Color(red: 0.22, green: 0.78, blue: 0.44)
        let mint = Color(red: 0.18, green: 0.74, blue: 0.66)
        let blue = Color(red: 0.24, green: 0.58, blue: 0.96)
        return VStack(spacing: 14) {
            HStack(alignment: .top, spacing: 26) {
                StatusRingView(
                    percent: 84,
                    fillLeft: green,
                    fillRight: green,
                    caption: "iPhone 84%",
                    accessibilityName: "",
                    glyph: .system("iphone"),
                    chargeMarks: RingChargeMark.placed([green])
                )
                .frame(width: 82)

                StatusRingView(
                    percent: 72,
                    fillLeft: mint,
                    fillRight: mint,
                    caption: "Watch 72%",
                    accessibilityName: "",
                    glyph: .system("applewatch")
                )
                .frame(width: 82)

                StatusRingView(
                    percent: 91,
                    fillLeft: blue,
                    fillRight: blue,
                    caption: "iPad 91%",
                    accessibilityName: "",
                    glyph: .system("ipad")
                )
                .frame(width: 82)
            }

            HStack(spacing: 10) {
                Label("USB", systemImage: "cable.connector")
                Image(systemName: "arrow.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.tertiary)
                Label("Wi-Fi", systemImage: "wifi")
            }
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .background(
                Color(nsColor: .windowBackgroundColor).opacity(0.85),
                in: Capsule()
            )
            .overlay {
                Capsule()
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
            }
        }
    }

    /// Page 4: Combined AirPods 3-segment ring (L / R / Case), Keyboard, and Headphones.
    private var accessoriesPreview: some View {
        let green = Color(red: 0.22, green: 0.78, blue: 0.44)
        let amber = Color(red: 0.96, green: 0.62, blue: 0.18)
        let cyan = Color(red: 0.22, green: 0.68, blue: 0.94)
        return HStack(alignment: .top, spacing: 26) {
            MeterRingView(
                segments: [
                    .init(progress: 0.90, color: green, caption: "R 90%"),
                    .init(progress: 0.65, color: amber, caption: "65%"),
                    .init(progress: 0.95, color: green, caption: "L 95%")
                ],
                glyph: .system("airpodspro"),
                glyphTint: nil,
                accessibilityValue: "",
                chargeMarks: [RingChargeMark(color: amber, slot: 0, angle: RingChargeLayout.meterCenters[1])]
            )
            .frame(width: 96)

            StatusRingView(
                percent: 78,
                fillLeft: cyan,
                fillRight: cyan,
                caption: "78%",
                accessibilityName: "",
                glyph: .system("keyboard")
            )
            .frame(width: 82)

            StatusRingView(
                percent: 82,
                fillLeft: green,
                fillRight: green,
                caption: "82%",
                accessibilityName: "",
                glyph: .system("headphones")
            )
            .frame(width: 82)
        }
    }

    private func menuBarSample(
        percent: Double,
        flowMode: EnergyFlowMode,
        style: MenuBarIconStyle,
        swatch: MenuBarTintSwatch
    ) -> some View {
        let appearance = NSApp.effectiveAppearance
        let tint = MenuBarTintScheme(
            preset: .custom,
            mode: .always,
            bands: [MenuBarTintBand(throughPercent: 100, swatch: swatch)]
        )
        let snapshot = PowerSnapshot(
            hasBattery: true,
            percent: percent,
            isCharging: flowMode == .charging,
            externalConnected: flowMode != .discharging,
            fullyCharged: false,
            adapterCeilingWatts: flowMode == .discharging ? 0 : 70,
            adapterInWatts: flowMode == .discharging ? 0 : 45,
            systemLoadWatts: 12,
            batteryWatts: flowMode == .charging ? 30 : -12,
            remainingCapacityWh: 50,
            missingCapacityWh: 10,
            systemTimeToEmptyMinutes: nil,
            systemTimeToFullMinutes: nil,
            timeToEmptyMinutes: nil,
            timeToFullMinutes: nil,
            flowMode: flowMode
        )
        let fill = tint.fill(percent: percent, flowMode: flowMode, appearance: appearance)
        let image = MenuBarBatteryRenderer.image(
            snapshot: snapshot,
            style: style,
            fill: fill,
            appearance: appearance,
            showChargeGlyphs: true
        )
        let scale: CGFloat = 1.45
        return HStack(spacing: 3) {
            Image(nsImage: image)
                .renderingMode(.original)
                .resizable()
                .interpolation(.high)
                .frame(width: image.size.width * scale, height: image.size.height * scale)
            if style.showsPercentBeside {
                Text("\(Int(percent))%")
                    .font(.system(size: 11 * scale, weight: .medium))
                    .monospacedDigit()
            }
        }
        .frame(height: 24)
    }
}

/// First-launch page. The book matches Settings; this view only adds the title.
private struct QuickStartLaunchView: View {
    var language: AppLanguage
    var dismiss: QuickStartDismissBox

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(Localization.string("settings.tab.quickStart", language: language))
                .font(.system(size: 26, weight: .bold))
                .foregroundStyle(.primary)
                .padding(.horizontal, QuickStartMetrics.horizontalPadding)
                .padding(.top, 24)
                .padding(.bottom, 4)

            QuickStartBook(language: language) {
                dismiss.close()
            }
            .padding(.horizontal, QuickStartMetrics.horizontalPadding)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .frame(width: QuickStartMetrics.width, alignment: .topLeading)
        .fixedSize(horizontal: true, vertical: true)
        .background(Color(nsColor: .windowBackgroundColor))
        .onExitCommand { dismiss.close() }
    }
}
