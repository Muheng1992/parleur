import AppKit
import SwiftUI

/// Floating, non-activating NSPanel that hosts `QuickSwitcherView`.
///
/// `nonactivatingPanel` keeps the panel from stealing key-window status from
/// whatever app the user is in — important because the typical flow is
/// "I'm typing in Slack, hit ⌘⌃, to flip target language, hit Esc, keep typing"
/// and we don't want to context-switch to Parleur just for that.
///
/// However, the panel still needs to receive keyboard input (Esc, picker
/// arrow keys), so we override `canBecomeKey` to return true. macOS handles
/// the rest: clicks outside the panel restore the prior key window.
@MainActor
final class QuickSwitcherPanelController {
    static let shared = QuickSwitcherPanelController()

    private var panel: NSPanel?
    private var localMonitor: Any?
    private var resignObserver: NSObjectProtocol?
    /// Snapshot of the conversation setting at the moment the panel was
    /// shown. Used to detect whether the user changed it before closing,
    /// which triggers a regenerate via `onSettingChanged`.
    private var settingAtShow: String?
    /// Fired on `close()` when the conversation setting differs from the
    /// snapshot taken on `show()`. The orchestrator hooks into this to
    /// re-translate the last run with the new setting.
    var onSettingChanged: (@MainActor () -> Void)?

    private init() {}

    func toggle(settings: AppSettings) {
        if let panel = panel, panel.isVisible {
            close()
        } else {
            show(settings: settings)
        }
    }

    func show(settings: AppSettings) {
        if panel == nil {
            panel = makePanel(settings: settings)
        }
        guard let panel = panel else { return }

        settingAtShow = settings.conversationSetting

        positionAtMouseScreenCenter(panel)

        installEscMonitor()
        installResignObserver(for: panel)

        // orderFrontRegardless so the panel appears even when the app is in
        // .accessory activation policy (LSUIElement = true). The panel is
        // .nonactivating so the foreground app keeps its activation.
        panel.orderFrontRegardless()
        panel.makeKey()
    }

    func close() {
        teardownMonitors()
        panel?.orderOut(nil)

        // Fire the change handler if the conversation setting moved while
        // the panel was open. Compare whitespace-trimmed forms so empty
        // vs all-space vs nil are treated as the same "no setting" state.
        if let before = settingAtShow {
            let after = AppSettings.shared.conversationSetting
            if normalize(before) != normalize(after) {
                onSettingChanged?()
            }
        }
        settingAtShow = nil
    }

    private func normalize(_ s: String) -> String {
        s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Panel construction

    private func makePanel(settings: AppSettings) -> NSPanel {
        // AppearanceHost wraps the SwiftUI tree so .preferredColorScheme
        // re-evaluates whenever settings.appearanceOverride changes.
        let view = AppearanceHost(settings) {
            QuickSwitcherView(onClose: { [weak self] in self?.close() })
                .environmentObject(settings)
                .environmentObject(PresetLibrary.shared)
        }

        let hosting = TransparentHostingController(rootView: view)
        hosting.view.wantsLayer = true
        hosting.view.layer?.backgroundColor = NSColor.clear.cgColor

        let styleMask: NSWindow.StyleMask = [.borderless, .nonactivatingPanel, .fullSizeContentView]
        let panel = QuickSwitcherPanel(
            contentRect: NSRect(x: 0, y: 0, width: 380, height: 260),
            styleMask: styleMask,
            backing: .buffered,
            defer: false
        )
        panel.contentViewController = hosting
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.backgroundColor = .clear
        panel.isOpaque = false
        // Window-server shadow on the rounded SwiftUI card's pixels —
        // .htShadow(.lg) inside the SwiftUI tree was being clipped to the
        // hosting view's rectangular bounds and showing as a grey rect.
        panel.hasShadow = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.animationBehavior = .utilityWindow
        // Theme follows AppearanceHost's SwiftUI .preferredColorScheme.
        // Don't touch panel.appearance — see HoverOverlayWindow for the
        // grey-rectangle-behind-rounded-card story.
        panel.contentView?.wantsLayer = true
        panel.contentView?.layer?.backgroundColor = NSColor.clear.cgColor
        return panel
    }

    private func positionAtMouseScreenCenter(_ panel: NSPanel) {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) })
            ?? NSScreen.main
            ?? NSScreen.screens.first
        guard let frame = screen?.visibleFrame else { return }
        let size = panel.frame.size
        let origin = NSPoint(
            x: frame.midX - size.width / 2,
            y: frame.midY - size.height / 2 + 60
        )
        panel.setFrameOrigin(origin)
    }

    // MARK: - Dismiss handling

    private func installEscMonitor() {
        teardownLocalMonitor()
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            // 53 = Escape. Returning nil swallows the event so it doesn't
            // bubble into the picker / SwiftUI.
            if event.keyCode == 53 {
                Task { @MainActor in self?.close() }
                return nil
            }
            return event
        }
    }

    private func installResignObserver(for panel: NSPanel) {
        teardownResignObserver()
        resignObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didResignKeyNotification,
            object: panel,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.close() }
        }
    }

    private func teardownMonitors() {
        teardownLocalMonitor()
        teardownResignObserver()
    }

    private func teardownLocalMonitor() {
        if let monitor = localMonitor {
            NSEvent.removeMonitor(monitor)
            localMonitor = nil
        }
    }

    private func teardownResignObserver() {
        if let observer = resignObserver {
            NotificationCenter.default.removeObserver(observer)
            resignObserver = nil
        }
    }
}

/// Subclass solely so `canBecomeKey` returns true for a borderless panel.
/// Without this the panel renders but cannot capture Esc / arrow keys for
/// the language pickers.
final class QuickSwitcherPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}
