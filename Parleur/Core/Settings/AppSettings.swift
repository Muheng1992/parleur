import Foundation
import Defaults

extension Defaults.Keys {
    // WHY: `targetTag` historically meant "the target language for write mode
    // (⌘⇧T)". Reading mode adds its own independent target (`readTargetTag`)
    // because the read/write pairs are usually inverses (write → 中 to 英 while
    // read → 英 to 中). Keeping the old key name avoids Defaults migration pain.
    static let targetTag = Key<String>("targetTag", default: "zh-Hant")
    static let readTargetTag = Key<String>("readTargetTag", default: "zh-Hant")
    /// 翻譯引擎（LLMEngine.rawValue）。所有翻譯模式共用。
    static let llmEngine = Key<String>(EngineSelection.defaultsKey, default: LLMEngine.default.rawValue)

    // Hover (read) mode tunables
    static let hoverEnabled = Key<Bool>("hoverEnabled", default: true)
    static let hoverModifier = Key<String>("hoverModifier", default: SettingsKeys.defaultHoverModifier)
    static let hoverDelayMs = Key<Int>("hoverDelayMs", default: 250)
    static let hoverOCREnabled = Key<Bool>("hoverOCREnabled", default: true)

    /// Appearance override for the app. "auto" follows the system appearance;
    /// "light" / "dark" force a scheme regardless of system setting.
    static let appearanceOverride = Key<String>(SettingsKeys.appearanceOverride, default: SettingsKeys.defaultAppearance)

    /// Free-form conversation setting injected into the write-mode prompt
    /// just before `<source>`. Default empty = no injection. Users edit this
    /// via the Quick Switcher panel (⌘⌃,); presets write into this single
    /// string, so there is no preset-choice state to persist.
    static let conversationSetting = Key<String>(SettingsKeys.conversationSetting, default: "")

    // WHY: 按住 Fn 語音輸入是 opt-in feature — 第一次裝 Mac 鍵盤的人不該預設
    // 被攔截 Fn 鍵。default false，user 在 General tab 開啟才會 install monitor。
    static let voiceInputEnabled = Key<Bool>("voiceInputEnabled", default: false)
    // WHY: 主要 use case 是中文使用者「講中文 → 翻成英文輸入」，
    // 所以 default 跟 write-mode targetTag 反向（後者預設 zh-Hant）。
    static let voiceInputTargetTag = Key<String>("voiceInputTargetTag", default: "en")
}

// WHY: Shared between AppSettings (via Defaults) and providers (which read
// UserDefaults directly because AppSettings.shared is @MainActor). Keep one source
// of truth to avoid drift between the two call sites.
enum SettingsKeys {
    static let readTargetTag = "readTargetTag"

    static let hoverModifier = "hoverModifier"
    /// Default modifier combo for hover mode. Two-key combo to avoid
    /// accidentally triggering while typing — a lone Option press happens too
    /// often during ordinary editing.
    static let defaultHoverModifier = "controlOption"

    static let appearanceOverride = "appearanceOverride"
    /// "auto" (default) = follow system. "light" / "dark" = force.
    static let defaultAppearance = "auto"

    static let conversationSetting = "conversationSetting"
}

@MainActor
final class AppSettings: ObservableObject {
    static let shared = AppSettings()

    @Published var targetTag: String {
        didSet { Defaults[.targetTag] = targetTag }
    }

    @Published var readTargetTag: String {
        didSet { Defaults[.readTargetTag] = readTargetTag }
    }

    /// 目前使用的翻譯引擎。
    @Published var engine: LLMEngine {
        didSet { Defaults[.llmEngine] = engine.rawValue }
    }

    @Published var hoverEnabled: Bool {
        didSet { Defaults[.hoverEnabled] = hoverEnabled }
    }

    @Published var hoverModifier: String {
        didSet { Defaults[.hoverModifier] = hoverModifier }
    }

    @Published var hoverDelayMs: Int {
        didSet { Defaults[.hoverDelayMs] = hoverDelayMs }
    }

    @Published var hoverOCREnabled: Bool {
        didSet { Defaults[.hoverOCREnabled] = hoverOCREnabled }
    }

    /// "auto" / "light" / "dark"
    @Published var appearanceOverride: String {
        didSet { Defaults[.appearanceOverride] = appearanceOverride }
    }

    /// Free-form conversation setting text injected as
    /// `<conversation-setting>` in every write-mode request. Empty string
    /// means "no setting" and nothing is injected.
    @Published var conversationSetting: String {
        didSet { Defaults[.conversationSetting] = conversationSetting }
    }

    /// 是否啟用「按住 Fn 鍵語音輸入」。關閉時 FnKeyMonitor 不會 install，
    /// 也就不會吃 Accessibility / 麥克風權限的 prompt。
    @Published var voiceInputEnabled: Bool {
        didSet { Defaults[.voiceInputEnabled] = voiceInputEnabled }
    }

    /// 語音輸入辨識完之後要翻成的目標語言。獨立於 `targetTag`（write mode），
    /// 因為兩者通常是反向：write mode 是「我打字翻給對方看」，voice 是「我講話
    /// 變成對方語言貼出去」。
    @Published var voiceInputTargetTag: String {
        didSet { Defaults[.voiceInputTargetTag] = voiceInputTargetTag }
    }

    private init() {
        self.targetTag = Defaults[.targetTag]
        self.readTargetTag = Defaults[.readTargetTag]
        self.engine = LLMEngine(rawValue: Defaults[.llmEngine]) ?? .default
        self.hoverEnabled = Defaults[.hoverEnabled]
        self.hoverModifier = Defaults[.hoverModifier]
        self.hoverDelayMs = Defaults[.hoverDelayMs]
        self.hoverOCREnabled = Defaults[.hoverOCREnabled]
        self.appearanceOverride = Self.validatedAppearance(Defaults[.appearanceOverride])
        self.conversationSetting = Defaults[.conversationSetting]
        self.voiceInputEnabled = Defaults[.voiceInputEnabled]
        self.voiceInputTargetTag = Defaults[.voiceInputTargetTag]
    }

    private static func validatedAppearance(_ stored: String) -> String {
        ["auto", "light", "dark"].contains(stored) ? stored : "auto"
    }
}
