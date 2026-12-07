import SwiftUI
import AVFoundation
import AppKit

struct GeneralTab: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var screenRecording: ScreenRecordingChecker

    @State private var pendingLangChange: UILang?
    /// 麥克風授權狀態。view 一進來輪詢一次；user 從 System Settings 回來後
    /// (NSApplication.didBecomeActiveNotification) 也重新查。
    @State private var micStatus: AVAuthorizationStatus = .notDetermined
    /// Accessibility 授權狀態（FnKeyMonitor 需要）。
    @State private var accessibilityTrusted: Bool = false

    private var appearanceHintKey: LocalizedStringKey {
        switch settings.appearanceOverride {
        case "light": return "Force light mode, regardless of System Settings."
        case "dark":  return "Force dark mode, regardless of System Settings."
        default:      return "Follow macOS System Settings → Appearance."
        }
    }

    var body: some View {
        HTSettingsPage(title: "General",
                       subtitle: "Languages, modes, and what runs in the background.") {
            VStack(alignment: .leading, spacing: HT.Space.s4) {
                displayLanguageCard
                appearanceCard
                writeModeCard
                readModeCard
                voiceInputCard
            }
        }
        .onAppear { refreshVoicePermissions() }
        .onReceive(NotificationCenter.default.publisher(
            for: NSApplication.didBecomeActiveNotification
        )) { _ in refreshVoicePermissions() }
        .onChange(of: settings.voiceInputEnabled) { newValue in
            // 用 macOS 13 兼容版 onChange（單參 closure）。toggle ON 時主動
            // prompt 麥克風（首次才會跳系統 dialog；已 .denied 不會跳，靠
            // 下面的 inline 提示引導去 Settings）。
            if newValue {
                Task {
                    _ = await MicrophoneCapturer.requestPermission()
                    refreshVoicePermissions()
                }
            }
        }
    }

    @MainActor
    private func refreshVoicePermissions() {
        micStatus = AVCaptureDevice.authorizationStatus(for: .audio)
        accessibilityTrusted = AXIsProcessTrusted()
    }

    // MARK: - Cards

    private var displayLanguageCard: some View {
        HTSettingsCard(
            title: "Display language",
            description: "Pick the language Parleur's own UI is shown in. Each option renders in its own script so you can spot your own.",
            icon: "globe",
            tint: .cyan
        ) {
            VStack(alignment: .leading, spacing: HT.Space.s3) {
                Picker("", selection: Binding(
                    get: { pendingLangChange ?? UIPrefs.current },
                    set: { newLang in
                        let changed = UIPrefs.set(newLang)
                        pendingLangChange = changed ? newLang : nil
                    }
                )) {
                    ForEach(UILang.allCases) { lang in
                        Text(verbatim: lang.displayName).tag(lang)
                    }
                }
                .labelsHidden()
                .frame(maxWidth: 280, alignment: .leading)

                if pendingLangChange != nil {
                    HStack(spacing: HT.Space.s2) {
                        Image(systemName: "arrow.clockwise.circle.fill")
                            .foregroundStyle(HT.Colors.accent)
                        Text("Restart Parleur to apply the new language.")
                            .htFont(.callout)
                            .foregroundStyle(HT.Colors.fg2)
                        Spacer()
                        HTButton.primary("Restart now", size: .small) {
                            UIPrefs.relaunchApp()
                        }
                    }
                    .padding(HT.Space.s3)
                    .background(
                        RoundedRectangle(cornerRadius: HT.Radius.r2)
                            .fill(HT.Colors.accentSoft)
                    )
                }
            }
        }
    }

    private var appearanceCard: some View {
        HTSettingsCard(
            title: "Appearance",
            description: appearanceHintKey,
            icon: "moon.stars",
            tint: .violet
        ) {
            Picker("", selection: $settings.appearanceOverride) {
                Text("Auto").tag("auto")
                Text("Light").tag("light")
                Text("Dark").tag("dark")
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(maxWidth: 320, alignment: .leading)
        }
    }

    private var writeModeCard: some View {
        HTSettingsCard(
            title: "Write mode",
            description: "Press ⌘⇧T to rewrite the selected text in your target language. Tone / register lives in the Quick Switcher (⌘⌃,) — not here.",
            icon: "square.and.pencil"
        ) {
            VStack(alignment: .leading, spacing: HT.Space.s3) {
                LabeledRow(label: "Target language") {
                    Picker("", selection: $settings.targetTag) {
                        ForEach(LanguageCatalog.allTags, id: \.self) { tag in
                            Text(LanguageCatalog.displayName(for: tag)).tag(tag)
                        }
                    }
                    .labelsHidden()
                    .frame(maxWidth: 280)
                }
            }
        }
    }

    private var readModeCard: some View {
        HTSettingsCard(
            title: "Read mode",
            description: "Hold ⌃⌥ and point at any paragraph to see it in your language right there — original text untouched.",
            icon: "hand.point.up.left",
            tint: .warm
        ) {
            VStack(alignment: .leading, spacing: HT.Space.s3) {
                LabeledRow(label: "Enable hover mode") {
                    HTToggleSwitch(isOn: $settings.hoverEnabled, tint: .accent)
                }
                Divider().overlay(HT.Colors.line)
                LabeledRow(label: "Target language") {
                    Picker("", selection: $settings.readTargetTag) {
                        ForEach(LanguageCatalog.allTags, id: \.self) { tag in
                            Text(LanguageCatalog.displayName(for: tag)).tag(tag)
                        }
                    }
                    .labelsHidden()
                    .frame(maxWidth: 280)
                    .disabled(!settings.hoverEnabled)
                }
                LabeledRow(label: "Trigger") {
                    Text("Hold ⌃⌥")
                        .htFont(.mono)
                        .foregroundStyle(HT.Colors.fg2)
                }
                LabeledRow(label: "Hover delay") {
                    HStack(spacing: HT.Space.s2) {
                        Slider(
                            value: Binding(
                                get: { Double(settings.hoverDelayMs) },
                                set: { settings.hoverDelayMs = Int($0) }
                            ),
                            in: 100...600,
                            step: 50
                        )
                        .frame(width: 180)
                        .disabled(!settings.hoverEnabled)
                        Text("\(settings.hoverDelayMs) ms")
                            .htFont(.mono)
                            .foregroundStyle(HT.Colors.fg2)
                            .monospacedDigit()
                            .frame(width: 64, alignment: .trailing)
                    }
                }
                Divider().overlay(HT.Colors.line)
                LabeledRow(label: "Read text in images & PDFs") {
                    HTToggleSwitch(isOn: $settings.hoverOCREnabled, tint: .accent)
                        .opacity(settings.hoverEnabled ? 1 : 0.5)
                        .allowsHitTesting(settings.hoverEnabled)
                }

                if settings.hoverOCREnabled {
                    if screenRecording.isGranted {
                        statusRow(
                            icon: "checkmark.circle.fill",
                            text: "Screen Recording: granted",
                            tone: .ok)
                    } else {
                        HStack(spacing: HT.Space.s2) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(HT.Colors.warn)
                            Text("Reading text from images needs Screen Recording permission.")
                                .htFont(.callout)
                                .foregroundStyle(HT.Colors.fg2)
                            Spacer()
                            HTButton.normal("Grant…", size: .small) {
                                screenRecording.requestAccess()
                            }
                        }
                    }
                }
            }
        }
    }

    private var voiceInputCard: some View {
        // WHY: 整段並列於 hover 設定的卡片。一個 toggle + 目標語言 picker，
        // 加上權限提醒——按 Fn 需要 Accessibility，麥克風要錄音權限。
        HTSettingsCard(
            title: "Voice input",
            description: "Hold the Fn key to start recording. Release to translate and paste — handy when typing in another language is slower than just speaking.",
            icon: "mic",
            tint: .mint
        ) {
            VStack(alignment: .leading, spacing: HT.Space.s3) {
                LabeledRow(label: "Enable voice input") {
                    HTToggleSwitch(isOn: $settings.voiceInputEnabled, tint: .accent)
                }
                Divider().overlay(HT.Colors.line)
                LabeledRow(label: "Target language") {
                    Picker("", selection: $settings.voiceInputTargetTag) {
                        ForEach(LanguageCatalog.allTags, id: \.self) { tag in
                            Text(LanguageCatalog.displayName(for: tag)).tag(tag)
                        }
                    }
                    .labelsHidden()
                    .frame(maxWidth: 280)
                    .disabled(!settings.voiceInputEnabled)
                }
                if settings.voiceInputEnabled {
                    Divider().overlay(HT.Colors.line)
                    permissionRow(
                        title: "Microphone access",
                        granted: micStatus == .authorized,
                        denied: micStatus == .denied || micStatus == .restricted,
                        deepLink: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone",
                        hint: "Required to capture audio when you hold Fn."
                    )
                    permissionRow(
                        title: "Accessibility access",
                        granted: accessibilityTrusted,
                        denied: !accessibilityTrusted,
                        deepLink: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility",
                        hint: "Required to listen for the global Fn key."
                    )
                }
            }
        }
    }

    @ViewBuilder
    private func permissionRow(
        title: LocalizedStringKey,
        granted: Bool,
        denied: Bool,
        deepLink: String,
        hint: LocalizedStringKey
    ) -> some View {
        HStack(alignment: .center, spacing: HT.Space.s2) {
            Image(systemName: granted ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(granted ? HT.Colors.ok : HT.Colors.warn)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).htFont(.callout)
                Text(hint).htFont(.caption).foregroundStyle(HT.Colors.fg3)
            }
            Spacer()
            if !granted {
                Button(denied ? "Open Settings" : "Grant…") {
                    if let url = URL(string: deepLink) {
                        NSWorkspace.shared.open(url)
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
    }

    @ViewBuilder
    private func statusRow(icon: String, text: LocalizedStringKey, tone: Tone) -> some View {
        let color: Color = {
            switch tone {
            case .ok: return HT.Colors.ok
            case .warn: return HT.Colors.warn
            }
        }()
        HStack(spacing: HT.Space.s2) {
            Image(systemName: icon).foregroundStyle(color)
            Text(text)
                .htFont(.callout)
                .foregroundStyle(HT.Colors.fg2)
        }
    }

    private enum Tone { case ok, warn }
}

/// Label-on-the-left, control-on-the-right row used inside a settings card.
/// Keeps every setting visually aligned without forcing System-Settings-style
/// chrome.
private struct LabeledRow<Trailing: View>: View {
    let label: LocalizedStringKey
    @ViewBuilder let trailing: () -> Trailing

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label)
                .htFont(.body)
                .foregroundStyle(HT.Colors.fg)
            Spacer(minLength: HT.Space.s3)
            trailing()
        }
    }
}
