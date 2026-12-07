import Foundation

enum TranslationError: Error, Equatable {
    case noApiKey
    case invalidApiKey
    case rateLimited
    case network
    case apiError(status: Int)
    case emptyResponse
    /// 翻譯服務暫時無法使用。原則上可重試。
    case providerUnavailable
    /// 找不到本機的 `claude` CLI（Claude Code 沒安裝，或不在預設路徑）。
    case cliNotFound
    /// `claude -p` 回報錯誤（未登入、額度用完、網路問題等），附 CLI 的訊息。
    case cliFailed(message: String)

    var userMessage: String {
        switch self {
        case .noApiKey:
            return "Add your API key in Parleur → API"
        case .invalidApiKey:
            return "API key was rejected"
        case .rateLimited:
            return "Rate limited — try again shortly"
        case .network:
            return "Network error — check connection"
        case .apiError(let status):
            return "Translation failed (HTTP \(status))"
        case .emptyResponse:
            return "Translation failed (empty response)"
        case .providerUnavailable:
            return "Translation provider is unavailable — try again shortly"
        case .cliNotFound:
            return "Claude Code CLI not found — install it or set CLAUDE_CLI_PATH"
        case .cliFailed(let message):
            return "Claude CLI error: \(message)"
        }
    }
}
