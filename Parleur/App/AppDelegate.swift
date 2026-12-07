import AppKit
import SwiftUI
import Combine

// WHY: macOS 26 broke SwiftUI's `Settings { }` scene and the previously-used
// independent Onboarding NSWindow — menu bar clicks no longer route to them.
// Collapse everything into a single AppKit-managed NSWindow whose content is a
// SwiftUI `MainWindowView` with a TabView (Setup / History / Dashboard /
// General / API / Shortcut). The AppDelegate owns the window lifecycle and the
// activation-policy promote/demote dance that LSUIElement apps require.
//
// AI-CAUTION: `AppDelegate.shared` is populated by macOS via the
// `@NSApplicationDelegateAdaptor` on ParleurApp. ParleurApp.init()
// reaches into `AppDelegate.shared` to hand it the `AccessibilityChecker`
// reference. Do not create a second instance manually.
final class AppDelegate: NSObject, NSApplicationDelegate, ObservableObject {
    static var shared: AppDelegate?

    var accessibility: AccessibilityChecker?
    var screenRecording: ScreenRecordingChecker?
    var hoverSession: HoverSessionController?
    var orchestrator: TranslateOrchestrator? {
        didSet {
            Task { @MainActor in observeOrchestrator() }
        }
    }

    /// 語音輸入 controller。由 ParleurApp.init 在啟動時注入。
    /// AppDelegate 只持有 reference + 控制 FnKeyMonitor 的開關生命週期，
    /// 真正的 capture / transcribe / paste 邏輯都在 controller 裡。
    var voiceInput: VoiceInputController? {
        didSet {
            Task { @MainActor in observeVoiceInputSettings() }
        }
    }
    /// Fn 鍵 monitor。隨 settings.voiceInputEnabled
    /// 動態 install / remove。沒裝 monitor 時這裡是 nil。
    private var fnMonitor: FnKeyMonitor?
    private var voiceObservers: Set<AnyCancellable> = []

    @Published var selectedTab: MainTab = .setup
    private var mainWindow: NSWindow?
    private var onboardingWindow: NSWindow?

    override init() {
        super.init()
        AppDelegate.shared = self
    }

    /// Previously this hooked `orchestrator.$isRunning` and `$progressDescription`
    /// to drive a corner "Thinking…" toast. The streaming overlay now renders
    /// the live partial text right next to the cursor, which both subsumes the
    /// progress feedback and puts the info where the user is actually looking
    /// — so the toast version was redundant. The orchestrator still publishes
    /// `isRunning` for the menu-bar icon's pulse animation, just no toast.
    @MainActor
    private func observeOrchestrator() {}

    /// 觀察 voiceInputEnabled 設定，必要時 install / 移除
    /// FnKeyMonitor。idempotent —— 同 toggle 多次切換不會 leak monitors。
    @MainActor
    private func observeVoiceInputSettings() {
        voiceObservers.removeAll()
        guard voiceInput != nil else { return }

        // 切 toggle 立刻生效。
        AppSettings.shared.$voiceInputEnabled
            .receive(on: RunLoop.main)
            .sink { [weak self] enabled in
                self?.applyVoiceInputState(enabled: enabled)
            }
            .store(in: &voiceObservers)

        // 一進來就同步一次，避免 didSet 第一次要等下次變化才 fire。
        applyVoiceInputState(enabled: AppSettings.shared.voiceInputEnabled)
    }

    @MainActor
    private func applyVoiceInputState(enabled: Bool) {
        guard let voice = voiceInput else { return }
        if enabled {
            // 開啟 toggle 時主動 warm up Whisper —— 第一次按 Fn 不要等 5 秒。
            voice.warmUp()
            if fnMonitor == nil {
                let monitor = FnKeyMonitor(
                    onPress: { [weak voice] in voice?.handleFnPress() },
                    onRelease: { [weak voice] in voice?.handleFnRelease() }
                )
                monitor.start()
                fnMonitor = monitor
            }
            // 主動 prompt 麥克風權限——這樣 user 在按 Fn 之前就知道要授權，
            // 而不是按下去才一臉困惑沒反應。fire-and-forget。
            Task { _ = await MicrophoneCapturer.requestPermission() }
        } else {
            fnMonitor?.stop()
            fnMonitor = nil
        }
    }

    // MARK: - Pure policy (testable)

    /// Pure decision function for whether the Setup tab should be auto-surfaced
    /// at launch. The only blocker the OS can keep the user behind is
    /// Accessibility permission. Extracted so the first-launch
    /// policy can be unit-tested without touching `NSWindow` or `UserDefaults`.
    static func shouldShowOnboarding(
        hasSeenOnboarding: Bool,
        accessibilityTrusted: Bool
    ) -> Bool {
        return !hasSeenOnboarding || !accessibilityTrusted
    }

    /// Pure helper for the menu bar's "Open Parleur…" default tab: land
    /// on History once the user is fully set up, else on Setup.
    static func defaultTabForMenuBarOpen(
        hasSeenOnboarding: Bool,
        accessibilityTrusted: Bool
    ) -> MainTab {
        let shouldSetup = shouldShowOnboarding(
            hasSeenOnboarding: hasSeenOnboarding,
            accessibilityTrusted: accessibilityTrusted
        )
        return shouldSetup ? .setup : .history
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleAnyWindowClose(_:)),
            name: NSWindow.willCloseNotification,
            object: nil
        )

        // Bridge system-theme changes + AppSettings.appearanceOverride into a
        // single notification that floating panels (hover overlay, toast,
        // quick switcher) subscribe to so they re-sync their NSPanel
        // appearance live.
        FloatingAppearance.startObserving(settings: AppSettings.shared)

        // WHY: Small delay so the menu bar install + hotkey registration
        // complete before we potentially steal focus with the main window.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            self?.maybeShowOnboarding()
        }
    }

    // MARK: - Public API

    /// Open the main window. Optionally switch to a specific tab. Safe to call
    /// repeatedly — the window is reused.
    @MainActor
    func showMainWindow(tab: MainTab? = nil) {
        if let tab = tab {
            selectedTab = tab
        }

        promoteActivationPolicy()

        if mainWindow == nil {
            mainWindow = buildMainWindow()
        }

        guard let window = mainWindow else { return }
        window.makeKeyAndOrderFront(nil)

        // WHY: On some macOS 26 builds the first `makeKeyAndOrderFront` after a
        // policy flip from `.accessory` to `.regular` fails to bring the window
        // forward. Re-issuing on the next runloop tick reliably hoists it.
        DispatchQueue.main.async {
            window.makeKeyAndOrderFront(nil)
        }
    }

    @MainActor
    func closeMainWindow() {
        mainWindow?.performClose(nil)
    }

    /// Open the first-launch walkthrough. Safe to call repeatedly — reuses an
    /// existing window if already visible.
    @MainActor
    func showOnboardingWizard() {
        promoteActivationPolicy()
        if let existing = onboardingWindow {
            existing.makeKeyAndOrderFront(nil)
            return
        }
        guard let accessibility = accessibility else { return }

        let settings = AppSettings.shared
        // forceWindowAppearance: titled NSWindow respects window.appearance,
        // and SwiftUI's .preferredColorScheme alone is sluggish at flipping
        // between forced theme and auto. The forcer is safe here because
        // the window has solid chrome (no transparent backing artifact).
        let root = AppearanceHost(settings, forceWindowAppearance: true) {
            OnboardingWindowView(onFinish: { [weak self] in
                self?.closeOnboardingWizard()
            })
            .environmentObject(accessibility)
            .environmentObject(settings)
            .environmentObject(screenRecording ?? ScreenRecordingChecker())
            .environmentObject(HoverMetrics.shared)
            .tint(HT.Colors.controlTint)
        }

        let hosting = NSHostingController(rootView: root)
        let window: NSWindow = NSWindow(contentViewController: hosting)
        window.title = "Welcome to Parleur"
        let onboardingMask: NSWindow.StyleMask = [.titled, .closable, .fullSizeContentView]
        window.styleMask = onboardingMask
        window.setContentSize(NSSize(width: 640, height: 560))
        window.isReleasedWhenClosed = false
        window.center()
        window.delegate = self
        onboardingWindow = window
        window.makeKeyAndOrderFront(nil)
        DispatchQueue.main.async { window.makeKeyAndOrderFront(nil) }
    }

    @MainActor
    private func closeOnboardingWizard() {
        onboardingWindow?.close()
        onboardingWindow = nil
    }

    // MARK: - Window construction

    @MainActor
    private func buildMainWindow() -> NSWindow? {
        guard let accessibility = accessibility else {
            // CONTEXT: unreachable in practice — ParleurApp.init() hands
            // us the checker before applicationDidFinishLaunching fires.
            return nil
        }

        let settings = AppSettings.shared
        let root = AppearanceHost(settings, forceWindowAppearance: true) {
            MainWindowView(delegate: self)
                .environmentObject(accessibility)
                .environmentObject(settings)
                .environmentObject(HistoryStore.shared)
                .environmentObject(HoverMetrics.shared)
                .environmentObject(screenRecording ?? ScreenRecordingChecker())
                .environmentObject(PresetLibrary.shared)
        }

        let hosting = NSHostingController(rootView: root)
        let window: NSWindow = NSWindow(contentViewController: hosting)
        window.title = "Parleur"
        let mainMask: NSWindow.StyleMask = [.titled, .closable, .resizable, .fullSizeContentView]
        window.styleMask = mainMask
        // WHY size: NavigationSplitView sidebar takes ~260pt; detail needs
        // ~720+ to render card-based layouts comfortably. 1080×760 hits
        // both. minWidth/minHeight in MainWindowView lets users shrink it.
        window.setContentSize(NSSize(width: 1080, height: 760))
        window.isReleasedWhenClosed = false
        window.center()
        window.delegate = self
        return window
    }

    // MARK: - Activation policy

    @MainActor
    private func promoteActivationPolicy() {
        if NSApp.activationPolicy() != .regular {
            NSApp.setActivationPolicy(.regular)
        }
        NSApp.activate(ignoringOtherApps: true)
    }

    @MainActor
    private func demoteActivationPolicyIfIdle() {
        // Count visible "real" windows (exclude the invisible menu-bar host
        // window that MenuBarExtra creates). If none remain, go back to
        // accessory so we vanish from the Dock.
        let realVisible = NSApp.windows.contains { w in
            guard w.isVisible else { return false }
            if w.className == "NSStatusBarWindow" { return false }
            if w.className.contains("MenuBar") { return false }
            if w.styleMask.rawValue == 0 { return false }
            return true
        }
        if !realVisible {
            NSApp.setActivationPolicy(.accessory)
        }
    }

    @objc private func handleAnyWindowClose(_ notification: Notification) {
        DispatchQueue.main.async { [weak self] in
            Task { @MainActor in
                self?.demoteActivationPolicyIfIdle()
            }
        }
    }

    // MARK: - Internal

    @MainActor
    private func maybeShowOnboarding() {
        let hasSeen = UserDefaults.standard.bool(forKey: "hasSeenOnboarding")
        let currentVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        let lastVersion = UserDefaults.standard.string(forKey: "lastLaunchedVersion") ?? ""
        let versionChanged = !currentVersion.isEmpty && currentVersion != lastVersion

        // WHY: Two different first-launch paths.
        //  1. User has never finished onboarding → show the guided wizard
        //     (covers brand-new installs AND previously-installed machines
        //      where the user never got through the steps).
        //  2. User has finished onboarding previously but this is a new
        //     version → show the main window so they know an update landed,
        //     drop them on History (their usual landing) unless prerequisites
        //     are missing.
        if !hasSeen {
            if !currentVersion.isEmpty {
                UserDefaults.standard.set(currentVersion, forKey: "lastLaunchedVersion")
            }
            showOnboardingWizard()
            return
        }

        if versionChanged {
            UserDefaults.standard.set(currentVersion, forKey: "lastLaunchedVersion")
            showMainWindow(tab: .history)
        }
    }
}

extension AppDelegate: NSWindowDelegate {
    func windowWillClose(_ notification: Notification) {
        // Handle the onboarding window first — if the user closes it via
        // the traffic light, drop our reference so the next show call builds
        // fresh. Do NOT auto-set hasSeenOnboarding: that only fires when they
        // click "Get Started" on the Done step.
        if (notification.object as? NSWindow) === onboardingWindow {
            onboardingWindow = nil
            return
        }
        guard (notification.object as? NSWindow) === mainWindow else { return }

        // WHY: The Setup tab no longer has its own Close button. We persist
        // `hasSeenOnboarding` when the user closes the main window, but only
        // if readiness is actually satisfied — otherwise a reluctant close
        // should still re-prompt next launch.
        let axTrusted = accessibility?.isTrusted ?? false
        let ready = !AppDelegate.shouldShowOnboarding(
            hasSeenOnboarding: true,
            accessibilityTrusted: axTrusted
        )
        if ready {
            UserDefaults.standard.set(true, forKey: "hasSeenOnboarding")
        }

        mainWindow = nil
    }
}
