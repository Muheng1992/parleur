import SwiftUI
import KeyboardShortcuts

// First-launch walkthrough. Linear gating: each step's Continue is enabled
// only when its prerequisite is met. Step state is persisted to
// UserDefaults so a permission-grant restart (Screen Recording) resumes
// in place rather than re-starting from the top.
//
// 本機版：沒有登入 / 訂閱步驟。Anthropic API key 在 build 時由
// scripts/sync-llm-keys.sh 打包進 App；沒有 key 時退回本機 `claude` CLI。
struct OnboardingWindowView: View {
    @EnvironmentObject private var accessibility: AccessibilityChecker
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var screenRecording: ScreenRecordingChecker
    @EnvironmentObject private var hoverMetrics: HoverMetrics

    @State private var step: Step = Self.loadSavedStep()
    /// 在 API key 步驟存入 key 後 +1，觸發重新計算 canAdvance。
    @State private var engineVersion = 0
    @State private var hoverTryOpenedAt: Date = .distantPast
    @State private var writeTryOpenedAt: Date = .distantPast
    @State private var lastWriteTranslationAt: Date = .distantPast

    /// Fired by AppDelegate when the user completes (or skips past Done).
    let onFinish: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            ProgressBar(step: step)
                .padding(.top, HT.Space.s4)
                .padding(.horizontal, HT.Space.s7)

            ScrollView {
                Group {
                    switch step {
                    case .welcome:          WelcomeStep()
                    case .accessibility:    AccessibilityStep()
                    case .apiKey:           APIKeyStep(onChange: { engineVersion += 1 })
                    case .writeLanguage:    WriteLanguageStep()
                    case .shortcut:         ShortcutStep()
                    case .tryWrite:         TryWriteStep(openedAt: writeTryOpenedAt, lastTranslationAt: $lastWriteTranslationAt)
                    case .hoverIntro:       HoverIntroStep()
                    case .hoverConfig:      HoverConfigStep()
                    case .hoverLanguage:    HoverLanguageStep()
                    case .tryHover:         TryHoverStep(openedAt: hoverTryOpenedAt)
                    case .ocr:              OCRStep()
                    case .done:             DoneStep()
                    }
                }
                .padding(.horizontal, HT.Space.s7)
                .padding(.vertical, HT.Space.s5)
                .frame(maxWidth: .infinity)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Divider().overlay(HT.Colors.line)
            NavigationBar(
                step: $step,
                canAdvance: canAdvance,
                canSkip: step.isSkippable,
                isLast: step == .done,
                onFinish: { markComplete(); onFinish() },
                onStepChange: persistStep
            )
            .padding(.horizontal, HT.Space.s6)
            .padding(.vertical, HT.Space.s4)
        }
        .frame(width: 720, height: 640)
        .background(HT.heroHalo)
        .onAppear {
            persistStep(step)
            if step == .tryWrite { writeTryOpenedAt = Date() }
            if step == .tryHover { hoverTryOpenedAt = Date() }
        }
        .onChange(of: step) { newStep in
            persistStep(newStep)
            if newStep == .tryWrite { writeTryOpenedAt = Date() }
            if newStep == .tryHover { hoverTryOpenedAt = Date() }
        }
    }

    // MARK: - Gating logic

    private var canAdvance: Bool {
        switch step {
        case .welcome:
            return true
        case .accessibility:
            return accessibility.isTrusted
        case .apiKey:
            _ = engineVersion
            return settings.engine.isReady
        case .writeLanguage:
            return !settings.targetTag.isEmpty
        case .shortcut:
            return KeyboardShortcuts.getShortcut(for: .translateSelection) != nil
        case .tryWrite:
            return lastWriteTranslationAt > writeTryOpenedAt
        case .hoverIntro:
            return true
        case .hoverConfig:
            return settings.hoverEnabled
        case .hoverLanguage:
            return !settings.readTargetTag.isEmpty
        case .tryHover:
            guard let lastSuccess = hoverMetrics.lastHoverSuccessAt else { return false }
            return lastSuccess > hoverTryOpenedAt
        case .ocr:
            return screenRecording.isGranted
        case .done:
            return true
        }
    }

    // MARK: - Persistence

    private static let stepKey = "walkthroughStep"
    private static let completedKey = "hasSeenOnboarding"

    static func loadSavedStep() -> Step {
        let raw = UserDefaults.standard.integer(forKey: stepKey)
        return Step(rawValue: raw) ?? .welcome
    }

    private func persistStep(_ s: Step) {
        UserDefaults.standard.set(s.rawValue, forKey: Self.stepKey)
    }

    private func markComplete() {
        UserDefaults.standard.set(true, forKey: Self.completedKey)
        UserDefaults.standard.removeObject(forKey: Self.stepKey)
    }
}

// MARK: - Step enum

enum Step: Int, CaseIterable {
    case welcome = 0
    case accessibility
    case apiKey
    case writeLanguage
    case shortcut
    case tryWrite
    case hoverIntro
    case hoverConfig
    case hoverLanguage
    case tryHover
    case ocr
    case done

    var title: String {
        switch self {
        case .welcome:       return "Welcome"
        case .accessibility: return "Accessibility"
        case .apiKey:        return "API Key"
        case .writeLanguage: return "Write Language"
        case .shortcut:      return "Shortcut"
        case .tryWrite:      return "Try Write"
        case .hoverIntro:    return "Hover Intro"
        case .hoverConfig:   return "Hover Config"
        case .hoverLanguage: return "Read Language"
        case .tryHover:      return "Try Hover"
        case .ocr:           return "OCR Access"
        case .done:          return "Done"
        }
    }

    var next: Step? { Step(rawValue: rawValue + 1) }

    /// 可略過的選用步驟：權限（輔助使用）、API key、語言、快捷鍵是必要的，
    /// 實際試用與懸停 / OCR 設定可以之後再做。
    var isSkippable: Bool {
        switch self {
        case .tryWrite, .hoverConfig, .tryHover, .ocr: return true
        default: return false
        }
    }
    var prev: Step? { Step(rawValue: rawValue - 1) }
}

// MARK: - Chrome

private struct ProgressBar: View {
    let step: Step

    var body: some View {
        HStack(spacing: 4) {
            ForEach(Step.allCases, id: \.rawValue) { s in
                Capsule()
                    .fill(s.rawValue <= step.rawValue
                          ? HT.Colors.accent
                          : HT.Colors.lineStrong)
                    .frame(height: 3)
            }
        }
    }
}

private struct NavigationBar: View {
    @Binding var step: Step
    let canAdvance: Bool
    /// 選用步驟（試用、懸停、OCR）在條件未達成時顯示 Skip。
    let canSkip: Bool
    let isLast: Bool
    let onFinish: () -> Void
    let onStepChange: (Step) -> Void

    var body: some View {
        HStack {
            if let prev = step.prev {
                HTButton.ghost("Back", size: .medium) {
                    withAnimation(.easeInOut(duration: 0.18)) { step = prev }
                    onStepChange(prev)
                }
            }
            Spacer()
            if isLast {
                HTButton.primary("Get started", size: .medium, action: onFinish)
            } else {
                if canSkip && !canAdvance, let next = step.next {
                    HTButton.ghost("Skip", size: .medium) {
                        withAnimation(.easeInOut(duration: 0.18)) { step = next }
                        onStepChange(next)
                    }
                }
                HTButton.primary("Continue", size: .medium, disabled: !canAdvance) {
                    guard canAdvance, let next = step.next else { return }
                    withAnimation(.easeInOut(duration: 0.18)) { step = next }
                    onStepChange(next)
                }
            }
        }
    }
}

// MARK: - Step layout helper

/// Centred step body: optional brand mark / icon, big title, body copy,
/// and any controls the step needs.
private struct StepLayout<Content: View>: View {
    var icon: String? = nil
    var brandMark: Bool = false
    let title: LocalizedStringKey
    let blurb: LocalizedStringKey
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(spacing: HT.Space.s4) {
            if brandMark {
                BrandMark(size: 96, animated: true)
            } else if let icon {
                ZStack {
                    Circle().fill(HT.Colors.accentSoft).frame(width: 72, height: 72)
                    Image(systemName: icon)
                        .font(.system(size: 30, weight: .light))
                        .foregroundStyle(HT.Colors.accent)
                }
            }
            VStack(spacing: HT.Space.s2) {
                Text(title)
                    .htFont(.title1)
                    .foregroundStyle(HT.Colors.fg)
                    .multilineTextAlignment(.center)
                Text(blurb)
                    .htFont(.body)
                    .foregroundStyle(HT.Colors.fg2)
                    .lineSpacing(HT.Typography.body.lineSpacing)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 520)
                    .fixedSize(horizontal: false, vertical: true)
            }
            content()
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Steps

private struct WelcomeStep: View {
    var body: some View {
        StepLayout(
            brandMark: true,
            title: "Welcome to Parleur",
            blurb: "Read and write any language on macOS. Press ⌘⇧T to rewrite what you're typing into another language. Hold ⌃⌥ and hover any paragraph to read it in yours. Let's set both modes up — about a minute."
        ) {
            EmptyView()
        }
    }
}

private struct AccessibilityStep: View {
    @EnvironmentObject private var accessibility: AccessibilityChecker

    var body: some View {
        StepLayout(
            icon: accessibility.isTrusted ? "checkmark.shield" : "lock.shield",
            title: "Grant Accessibility",
            blurb: "Parleur simulates ⌘C and ⌘V to grab your selection and paste the rewritten text back, and reads paragraph text for hover mode. macOS requires explicit permission for both."
        ) {
            VStack(spacing: HT.Space.s2) {
                if accessibility.isTrusted {
                    HTCapsule(text: String(localized: "Access granted"), tone: .ok)
                } else {
                    HTButton.primary("Grant Accessibility…", size: .medium) {
                        accessibility.promptAndOpenSettings()
                    }
                    Text("Click above, flip the switch in System Settings, then come back. The indicator updates automatically — no restart.")
                        .htFont(.caption)
                        .foregroundStyle(HT.Colors.fg3)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 460)
                }
            }
        }
        .onAppear { accessibility.startPolling(interval: 1.0) }
        .onDisappear { accessibility.stopPolling() }
    }
}

private struct APIKeyStep: View {
    let onChange: () -> Void

    var body: some View {
        StepLayout(
            icon: "key",
            title: "Bring your own API key",
            blurb: "Parleur calls the AI provider directly with your own key — no account, no Parleur server. Pick a provider and paste a key, or use Claude Code if it's installed."
        ) {
            EngineSettingsEditor(onChange: onChange)
                .frame(maxWidth: 520)
        }
    }
}

private struct WriteLanguageStep: View {
    @EnvironmentObject private var settings: AppSettings

    var body: some View {
        StepLayout(
            icon: "square.and.pencil",
            title: "Write mode",
            blurb: "Write mode (⌘⇧T) rewrites selected text into your target language. Pick the target language you write in."
        ) {
            VStack(alignment: .leading, spacing: HT.Space.s3) {
                HStack {
                    Text("Target language")
                        .htFont(.subhead)
                        .foregroundStyle(HT.Colors.fg2)
                    Spacer()
                    Picker("", selection: $settings.targetTag) {
                        ForEach(LanguageCatalog.allTags, id: \.self) { tag in
                            Text(LanguageCatalog.displayName(for: tag)).tag(tag)
                        }
                    }
                    .labelsHidden()
                    .frame(maxWidth: 240)
                }
                Text("Tone / register is set later via the Quick Switcher (⌘⌃,) — choose a preset like “Friend” or “Client”, or write your own.")
                    .htFont(.caption)
                    .foregroundStyle(HT.Colors.fg3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(HT.Space.s4)
            .frame(maxWidth: 520, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: HT.Radius.r4)
                    .fill(HT.Colors.fill2)
            )
            .overlay(
                RoundedRectangle(cornerRadius: HT.Radius.r4)
                    .stroke(HT.Colors.line, lineWidth: 1)
            )
        }
    }
}

private struct ShortcutStep: View {
    var body: some View {
        StepLayout(
            icon: "keyboard",
            title: "Your shortcuts",
            blurb: "Two fixed shortcuts. No configuration — chosen so they don't collide with common Mac hotkeys."
        ) {
            VStack(spacing: HT.Space.s2) {
                shortcutRow(title: "Translate & replace",
                            blurb: "Select text, press the shortcut.",
                            keys: ["⌘", "⇧", "T"])
                shortcutRow(title: "Hover to read",
                            blurb: "Hold the combo, point at any paragraph.",
                            keys: ["⌃", "⌥"])
            }
            .frame(maxWidth: 520)
        }
    }

    private func shortcutRow(title: LocalizedStringKey,
                             blurb: LocalizedStringKey,
                             keys: [String]) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .htFont(.headline)
                    .foregroundStyle(HT.Colors.fg)
                Text(blurb)
                    .htFont(.caption)
                    .foregroundStyle(HT.Colors.fg3)
            }
            Spacer()
            HStack(spacing: 4) {
                ForEach(Array(keys.enumerated()), id: \.offset) { _, k in
                    HTKbd(text: k, size: .medium)
                }
            }
        }
        .padding(HT.Space.s4)
        .background(
            RoundedRectangle(cornerRadius: HT.Radius.r3)
                .fill(HT.Colors.fill2)
        )
    }
}

private struct TryWriteStep: View {
    let openedAt: Date
    @Binding var lastTranslationAt: Date

    @EnvironmentObject private var settings: AppSettings
    @State private var text: String = ""
    @State private var previousText: String = ""
    @FocusState private var focused: Bool

    var body: some View {
        StepLayout(
            icon: "wand.and.stars",
            title: "Try write mode",
            blurb: "Type a sentence below, select all of it, and press your shortcut. It'll be rewritten in \(LanguageCatalog.displayName(for: settings.targetTag)) right here — you can't continue until you've tried it once."
        ) {
            VStack(spacing: HT.Space.s3) {
                TextField("Write a sentence…", text: $text, axis: .vertical)
                    .textFieldStyle(.plain)
                    .htFont(.body)
                    .lineLimit(2...4)
                    .focused($focused)
                    .padding(HT.Space.s3)
                    .background(
                        RoundedRectangle(cornerRadius: HT.Radius.r3)
                            .fill(HT.Colors.bgRaised)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: HT.Radius.r3)
                            .stroke(focused ? HT.Colors.accent : HT.Colors.lineStrong, lineWidth: 1)
                    )
                    .frame(maxWidth: 520)
                    .onAppear {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { focused = true }
                        previousText = text
                    }
                    .onChange(of: text) { newValue in
                        if newValue != previousText && !newValue.isEmpty {
                            lastTranslationAt = Date()
                        }
                        previousText = newValue
                    }

                HStack(spacing: HT.Space.s2) {
                    Text("Press")
                        .htFont(.caption)
                        .foregroundStyle(HT.Colors.fg3)
                    HStack(spacing: 4) {
                        HTKbd(text: "⌘", size: .small)
                        HTKbd(text: "⇧", size: .small)
                        HTKbd(text: "T", size: .small)
                    }
                    Text("to rewrite")
                        .htFont(.caption)
                        .foregroundStyle(HT.Colors.fg3)
                }

                if lastTranslationAt > openedAt {
                    HTCapsule(text: String(localized: "Nice — got it"), tone: .ok)
                }
            }
        }
    }
}

private struct HoverIntroStep: View {
    var body: some View {
        StepLayout(
            icon: "hand.point.up.left.fill",
            title: "Meet hover mode",
            blurb: "Hold a modifier key and point your cursor at any paragraph on screen. The same text appears next to it in your language — the original is never modified. Ideal for reading articles or documentation without breaking flow."
        ) {
            EmptyView()
        }
    }
}

private struct HoverConfigStep: View {
    @EnvironmentObject private var settings: AppSettings

    var body: some View {
        StepLayout(
            icon: "dot.radiowaves.left.and.right",
            title: "Enable hover mode",
            blurb: "Hold ⌃⌥ (Control + Option) and point at any paragraph — your language version appears beside it. Release to dismiss. The two-key combo prevents stray Option presses during typing."
        ) {
            VStack(alignment: .leading, spacing: HT.Space.s3) {
                HStack {
                    Text("Enable hover mode")
                        .htFont(.body)
                        .foregroundStyle(HT.Colors.fg)
                    Spacer()
                    HTToggleSwitch(isOn: $settings.hoverEnabled, tint: .accent)
                }
                Divider().overlay(HT.Colors.line)
                HStack {
                    Text("Trigger")
                        .htFont(.body)
                        .foregroundStyle(HT.Colors.fg)
                    Spacer()
                    HStack(spacing: 4) {
                        HTKbd(text: "⌃", size: .small)
                        HTKbd(text: "⌥", size: .small)
                    }
                }
            }
            .padding(HT.Space.s4)
            .frame(maxWidth: 520)
            .background(
                RoundedRectangle(cornerRadius: HT.Radius.r4)
                    .fill(HT.Colors.fill2)
            )
            .overlay(
                RoundedRectangle(cornerRadius: HT.Radius.r4)
                    .stroke(HT.Colors.line, lineWidth: 1)
            )
        }
    }
}

private struct HoverLanguageStep: View {
    @EnvironmentObject private var settings: AppSettings

    var body: some View {
        StepLayout(
            icon: "globe.asia.australia",
            title: "Hover language",
            blurb: "Hover renders paragraphs *into* this language when you point at them. Independent from write mode — many users write in their native language but read articles in another."
        ) {
            VStack(alignment: .leading, spacing: HT.Space.s3) {
                HStack {
                    Text("Read into")
                        .htFont(.subhead)
                        .foregroundStyle(HT.Colors.fg2)
                    Spacer()
                    Picker("", selection: $settings.readTargetTag) {
                        ForEach(LanguageCatalog.allTags, id: \.self) { tag in
                            Text(LanguageCatalog.displayName(for: tag)).tag(tag)
                        }
                    }
                    .labelsHidden()
                    .frame(maxWidth: 240)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("• Write mode: \(LanguageCatalog.displayName(for: settings.targetTag))")
                    Text("• Hover mode: \(LanguageCatalog.displayName(for: settings.readTargetTag))")
                }
                .htFont(.caption)
                .foregroundStyle(HT.Colors.fg3)
            }
            .padding(HT.Space.s4)
            .frame(maxWidth: 520, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: HT.Radius.r4)
                    .fill(HT.Colors.fill2)
            )
            .overlay(
                RoundedRectangle(cornerRadius: HT.Radius.r4)
                    .stroke(HT.Colors.line, lineWidth: 1)
            )
        }
    }
}

private struct TryHoverStep: View {
    let openedAt: Date

    @EnvironmentObject private var hoverMetrics: HoverMetrics

    private var sampleParagraph: String {
        "Parleur is a productivity tool for people who read in more than one language. Instead of copying foreign-language text into another tab, you just hover — and your language version appears without touching the page."
    }

    private var didSucceed: Bool {
        guard let lastSuccess = hoverMetrics.lastHoverSuccessAt else { return false }
        return lastSuccess > openedAt
    }

    var body: some View {
        StepLayout(
            icon: didSucceed ? "checkmark.seal.fill" : "hand.point.up.left",
            title: "Try hover mode",
            blurb: "Hold ⌃⌥ and point at the paragraph below. Your language version appears beside it — you can't continue until you've triggered one."
        ) {
            VStack(spacing: HT.Space.s3) {
                Text(sampleParagraph)
                    .htFont(.body)
                    .foregroundStyle(HT.Colors.fg)
                    .lineSpacing(HT.Typography.body.lineSpacing)
                    .padding(HT.Space.s4)
                    .frame(maxWidth: 540)
                    .background(
                        RoundedRectangle(cornerRadius: HT.Radius.r4)
                            .fill(HT.Colors.fill2)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: HT.Radius.r4)
                            .stroke(HT.Colors.line, lineWidth: 1)
                    )

                if didSucceed {
                    HTCapsule(text: String(localized: "Nice — got it"), tone: .ok)
                } else {
                    Text("Waiting for your first hover…")
                        .htFont(.caption)
                        .foregroundStyle(HT.Colors.fg3)
                }
            }
        }
    }
}

private struct OCRStep: View {
    @EnvironmentObject private var screenRecording: ScreenRecordingChecker
    @EnvironmentObject private var settings: AppSettings

    var body: some View {
        StepLayout(
            icon: screenRecording.isGranted ? "checkmark.shield" : "rectangle.on.rectangle",
            title: "Read text in images, PDFs & Chrome",
            blurb: "Most apps (Safari, Notes, Mail) hand text to Parleur directly — hover works straight away. For Chrome tabs, PDFs, and pictures that don't share their text, Parleur reads the screen instead — that needs macOS Screen Recording permission."
        ) {
            VStack(spacing: HT.Space.s2) {
                if screenRecording.isGranted {
                    HTCapsule(text: String(localized: "Screen Recording granted"), tone: .ok)
                } else {
                    HTButton.primary("Grant Screen Recording…", size: .medium) {
                        screenRecording.requestAccess()
                    }
                    Text("macOS may ask you to quit and reopen Parleur. Don't worry — your progress is saved, the walkthrough resumes here.")
                        .htFont(.caption)
                        .foregroundStyle(HT.Colors.fg3)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 460)
                }
            }
        }
        .onAppear {
            if !settings.hoverOCREnabled { settings.hoverOCREnabled = true }
            screenRecording.startPolling(interval: 0.8)
        }
        .onDisappear { screenRecording.stopPolling() }
    }
}

private struct DoneStep: View {
    var body: some View {
        StepLayout(
            brandMark: true,
            title: "You're all set",
            blurb: "Change any of these settings anytime from the menu bar → Open Parleur. Hover and write modes are ready to go."
        ) {
            EmptyView()
        }
    }
}
