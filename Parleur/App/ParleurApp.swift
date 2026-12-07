import SwiftUI
import KeyboardShortcuts

@main
struct ParleurApp: App {
    // WHY: AppDelegate owns the single main NSWindow — see AppDelegate.swift
    // for rationale. The adaptor creates the delegate before `init()` runs.
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    @StateObject private var settings = AppSettings.shared
    @StateObject private var accessibility: AccessibilityChecker
    @StateObject private var screenRecording: ScreenRecordingChecker
    @StateObject private var orchestrator: TranslateOrchestrator
    @StateObject private var hotkeyManager: HotkeyManager
    @StateObject private var hoverSession: HoverSessionController
    @StateObject private var voiceInput: VoiceInputController

    init() {
        // CONTEXT: Apply the saved UI language BEFORE any view, formatter or
        // bundle string is read. `Bundle.main.preferredLocalizations` is
        // computed lazily on first access and cached; pushing our pick into
        // `AppleLanguages` here ensures every later `Text("…")` and
        // `String(localized: "…")` resolves against the correct .lproj.
        UIPrefs.applyToBundleAtLaunch()

        let accessibility = AccessibilityChecker()
        let screenRecording = ScreenRecordingChecker()
        let synthesizer = KeyEventSynthesizer()
        let capture = ClipboardCaptureService(synthesizer: synthesizer)
        // BYOK：依使用者在「API」分頁選的引擎（Anthropic / OpenAI / Gemini /
        // 本機 Claude CLI）直接呼叫，不經過任何自架 server。
        // orchestrator / hover / voice 共用；每次翻譯才解析引擎，切換立即生效。
        let provider: TranslationProvider = EngineRoutingProvider()
        let orchestrator = TranslateOrchestrator(
            capture: capture,
            synthesizer: synthesizer,
            provider: provider,
            accessibility: accessibility,
            settings: AppSettings.shared,
            history: HistoryStore.shared,
            notify: { title, body in
                Task { await NotificationPresenter.post(title: title, body: body) }
            }
        )
        let hotkey = HotkeyManager(
            onTrigger: { [weak orchestrator] in
                await orchestrator?.run()
            },
            onQuickSwitcher: {
                Task { @MainActor in
                    QuickSwitcherPanelController.shared.toggle(
                        settings: AppSettings.shared
                    )
                }
            }
        )
        let hoverSession = HoverSessionController(
            provider: provider,
            settings: AppSettings.shared,
            capture: capture
        )

        // 並行於 hotkey + hover：第三條 trigger pipeline。VoiceInputController
        // 自己持有 microphone / whisperKit / pasteboard，這裡只負責建構 + 注入。
        let voice = VoiceInputController(
            provider: provider,
            synthesizer: synthesizer,
            settings: AppSettings.shared
        )

        _accessibility = StateObject(wrappedValue: accessibility)
        _screenRecording = StateObject(wrappedValue: screenRecording)
        _orchestrator = StateObject(wrappedValue: orchestrator)
        _hotkeyManager = StateObject(wrappedValue: hotkey)
        _hoverSession = StateObject(wrappedValue: hoverSession)
        _voiceInput = StateObject(wrappedValue: voice)

        // WHY: hand the checker to the AppDelegate so it can build MainWindowView
        // with the same instance SwiftUI has already @StateObject'd.
        AppDelegate.shared?.accessibility = accessibility
        AppDelegate.shared?.screenRecording = screenRecording
        // WHY: AppDelegate subscribes to orchestrator.isRunning to drive the
        // Toast HUD — setting the property triggers the Combine sink.
        AppDelegate.shared?.orchestrator = orchestrator
        AppDelegate.shared?.hoverSession = hoverSession
        // Voice input：AppDelegate 啟動時觀察 settings.voiceInputEnabled，
        // 視情況 install / 移除 FnKeyMonitor。
        AppDelegate.shared?.voiceInput = voice

        // Kick off hover mode when the app launches. The controller itself
        // checks `hoverEnabled` before actually installing monitors.
        Task { @MainActor in
            hoverSession.start()
        }

        // Regenerate-on-setting-change: if the user opens the Quick
        // Switcher, changes the conversation setting, and hits Done,
        // rerun the most recent translation with the new setting. The
        // orchestrator writes the result to the clipboard and toasts the
        // user to ⌘V. The active setting itself is surfaced in the
        // MenuBarLabel, so no separate HUD is needed.
        Task { @MainActor in
            QuickSwitcherPanelController.shared.onSettingChanged = { [weak orchestrator] in
                Task { await orchestrator?.regenerateLastRun() }
            }
        }
    }

    var body: some Scene {
        MenuBarExtra {
            // forceWindowAppearance: MenuBarExtra(.window) doesn't honor
            // SwiftUI's .preferredColorScheme on macOS 14+; we have to
            // reach the popover NSWindow and set .appearance directly.
            AppearanceHost(settings, forceWindowAppearance: true) {
                MenuBarContentView()
                    .environmentObject(settings)
                    .environmentObject(hotkeyManager)
                    .environmentObject(accessibility)
                    .environmentObject(screenRecording)
                    .environmentObject(orchestrator)
                    .environmentObject(hoverSession)
                    .environmentObject(HistoryStore.shared)
                    .environmentObject(PresetLibrary.shared)
            }
        } label: {
            MenuBarLabel()
                .environmentObject(orchestrator)
                .environmentObject(settings)
                .environmentObject(PresetLibrary.shared)
        }
        // WHY .window: renders SwiftUI content as a styled popover instead
        // of a native macOS menu. Lets us ship the HT-branded design (rows
        // with hover accent, capsules, toggles) — `.menu` would flatten it
        // all back to system menu items.
        .menuBarExtraStyle(.window)
    }
}
