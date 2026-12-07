import Foundation

/// 翻譯引擎。使用者在「API」分頁選一個，所有翻譯（⌘⇧T / Hover / 語音）共用。
///
/// 每個 API 引擎只鎖定一個模型：選翻譯品質夠好、便宜、延遲低的那個，
/// 不開放模型選單，避免使用者選到又慢又貴的模型。
/// 有更好的模型（品質與價格都更好）時直接替換 entry，不要新增第二個。
enum LLMEngine: String, CaseIterable, Identifiable, Sendable {
    case anthropic
    case openai
    case gemini
    /// 不用 API key，透過本機已登入的 Claude Code CLI（`claude -p`）翻譯。
    case claudeCLI = "claude-cli"

    static let `default`: LLMEngine = .anthropic

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .anthropic: return "Anthropic"
        case .openai:    return "OpenAI"
        case .gemini:    return "Gemini"
        case .claudeCLI: return "Claude CLI"
        }
    }

    /// 送給 API 的模型 id。
    var modelId: String {
        switch self {
        case .anthropic: return "claude-haiku-5-5"
        case .openai:    return "gpt-5-mini"
        case .gemini:    return "gemini-2.5-flash-lite"
        case .claudeCLI: return ClaudeCLIProvider.model
        }
    }

    var modelDisplayName: String {
        switch self {
        case .anthropic: return "Claude Haiku 5.5"
        case .openai:    return "GPT-5 mini"
        case .gemini:    return "Gemini 2.5 Flash-Lite"
        case .claudeCLI: return "Claude Haiku（Claude Code 登入）"
        }
    }

    /// 是否需要 API key。
    var needsAPIKey: Bool { self != .claudeCLI }

    /// 環境變數 / 開發用 plist 裡的 key 名稱。
    var keyName: String? {
        switch self {
        case .anthropic: return "ANTHROPIC_API_KEY"
        case .openai:    return "OPENAI_API_KEY"
        case .gemini:    return "GEMINI_API_KEY"
        case .claudeCLI: return nil
        }
    }

    /// 申請 API key 的頁面。
    var getKeyURL: URL? {
        switch self {
        case .anthropic: return URL(string: "https://console.anthropic.com/settings/keys")
        case .openai:    return URL(string: "https://platform.openai.com/api-keys")
        case .gemini:    return URL(string: "https://aistudio.google.com/apikey")
        case .claudeCLI: return URL(string: "https://docs.claude.com/en/docs/claude-code/overview")
        }
    }

    /// 只有 API 引擎（不含 CLI）。
    static var apiEngines: [LLMEngine] { allCases.filter(\.needsAPIKey) }
}

/// 舊介面相容層：CatalogAccess 等處以字串 provider id 查預設模型。
enum ModelCatalog {
    struct Entry: Hashable {
        let id: String
        let displayName: String
    }

    /// 每個 provider 只有一個模型（見 LLMEngine）。bundle JSON 產生器使用。
    static func list(for provider: String) -> [Entry] {
        let engine = LLMEngine(rawValue: provider) ?? .default
        return [Entry(id: engine.modelId, displayName: engine.modelDisplayName)]
    }

    static func defaultModel(for provider: String) -> String {
        (LLMEngine(rawValue: provider) ?? .default).modelId
    }

    static func providerDisplayName(_ provider: String) -> String {
        (LLMEngine(rawValue: provider) ?? .default).displayName
    }
}
