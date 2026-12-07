import Foundation

// CONTEXT: BYOK 的三個 API provider（Anthropic / OpenAI / Gemini）。三家都用
// SSE 串流，差別只在 request 格式與每筆 `data:` payload 的解析，所以共用
// `StreamingAPI.run`，各家只提供 request builder 與 parser。
//
// Prompt 一律由本機組裝：CatalogAccess.systemPrompt + SystemPrompt.wrap
// （見 `PromptBuilder`），三家與 Claude CLI 拿到的 prompt 完全相同。

enum PromptBuilder {
    /// 組出 (system, user) 兩段文字。
    static func build(for request: TranslationRequest) -> (system: String, user: String) {
        let system = CatalogAccess.systemPrompt(
            intent: request.intent,
            targetTag: request.targetTag,
            source: request.text
        )
        let user = SystemPrompt.wrap(
            text: request.text,
            contextBefore: request.contextBefore,
            contextAfter: request.contextAfter,
            conversationSetting: request.conversationSetting,
            preset: request.preset,
            targetTag: request.targetTag
        )
        return (system, user)
    }
}

/// 單筆 SSE payload 的解析結果。
enum StreamChunk: Equatable {
    case text(String)
    case done
    case failure(TranslationError)
    case ignore
}

enum StreamingAPI {
    static let maxOutputTokens = 2048

    /// 共用的 HTTP 狀態碼對應。
    static func error(forStatus code: Int) -> TranslationError? {
        switch code {
        case 200..<300: return nil
        case 401, 403:  return .invalidApiKey
        case 429:       return .rateLimited
        case 503, 529:  return .providerUnavailable
        default:        return .apiError(status: code)
        }
    }

    static func stream(
        session: URLSession,
        request: URLRequest,
        parse: @escaping @Sendable (String) -> StreamChunk
    ) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let (bytes, response) = try await session.bytes(for: request)
                    guard let http = response as? HTTPURLResponse else { throw TranslationError.network }
                    if let error = error(forStatus: http.statusCode) { throw error }

                    var anyText = false
                    lines: for try await line in bytes.lines {
                        try Task.checkCancellation()
                        guard let payload = SSE.dataPayload(from: line) else { continue }
                        switch parse(payload) {
                        case .text(let t):
                            anyText = true
                            continuation.yield(t)
                        case .done:
                            break lines
                        case .failure(let e):
                            throw e
                        case .ignore:
                            continue
                        }
                    }
                    if !anyText { throw TranslationError.emptyResponse }
                    continuation.finish()
                } catch let urlErr as URLError {
                    continuation.finish(throwing: urlErr.code == .cancelled ? CancellationError() : TranslationError.network)
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { @Sendable _ in task.cancel() }
        }
    }

    static func jsonObject(_ payload: String) -> [String: Any]? {
        guard let data = payload.data(using: .utf8) else { return nil }
        return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    }

    static func makeRequest(url: URL, headers: [String: String], body: [String: Any]) throws -> URLRequest {
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 60
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        return req
    }
}

/// 把 streaming 收斂成一次性結果的共用實作。
protocol StreamingTranslationProvider: TranslationProvider {
    func makeURLRequest(for request: TranslationRequest) throws -> URLRequest
    var session: URLSession { get }
    static func parse(_ payload: String) -> StreamChunk
}

extension StreamingTranslationProvider {
    func translate(_ request: TranslationRequest) async throws -> TranslationResult {
        var out = ""
        for try await delta in translateStreaming(request) { out += delta }
        guard !out.isEmpty else { throw TranslationError.emptyResponse }
        return TranslationResult(translatedText: out)
    }

    func translateStreaming(_ request: TranslationRequest) -> AsyncThrowingStream<String, Error> {
        do {
            return StreamingAPI.stream(session: session, request: try makeURLRequest(for: request), parse: Self.parse)
        } catch {
            return AsyncThrowingStream { $0.finish(throwing: error) }
        }
    }
}

// MARK: - Anthropic

struct AnthropicProvider: StreamingTranslationProvider {
    let apiKey: String
    var session: URLSession = .shared

    func makeURLRequest(for request: TranslationRequest) throws -> URLRequest {
        let prompt = PromptBuilder.build(for: request)
        return try StreamingAPI.makeRequest(
            url: URL(string: "https://api.anthropic.com/v1/messages")!,
            headers: ["x-api-key": apiKey, "anthropic-version": "2023-06-01"],
            body: [
                "model": LLMEngine.anthropic.modelId,
                "max_tokens": StreamingAPI.maxOutputTokens,
                "stream": true,
                // WHY: Haiku 5.5 預設 effort 是 medium、adaptive thinking 預設開啟。
                // 遇到 Whisper 雜訊時會開始 thinking，輸出變慢、會保留幻覺句，
                // 偶爾還把推理過程寫進正文（例如 "Whisper artefacts removed…"）。
                // 翻譯不需要深度推理：low 實測不觸發 thinking、清理更乾淨、約 20 token。
                "output_config": ["effort": "low"],
                "system": prompt.system,
                "messages": [["role": "user", "content": prompt.user]]
            ]
        )
    }

    static func parse(_ payload: String) -> StreamChunk {
        guard let obj = StreamingAPI.jsonObject(payload), let type = obj["type"] as? String else { return .ignore }
        switch type {
        case "content_block_delta":
            guard let delta = obj["delta"] as? [String: Any],
                  delta["type"] as? String == "text_delta",
                  let text = delta["text"] as? String, !text.isEmpty else { return .ignore }
            return .text(text)
        case "message_stop":
            return .done
        case "error":
            let errType = (obj["error"] as? [String: Any])?["type"] as? String
            return .failure(errType == "overloaded_error" ? .providerUnavailable : .apiError(status: 500))
        default:
            return .ignore
        }
    }
}

// MARK: - OpenAI

struct OpenAIProvider: StreamingTranslationProvider {
    let apiKey: String
    var session: URLSession = .shared

    func makeURLRequest(for request: TranslationRequest) throws -> URLRequest {
        let prompt = PromptBuilder.build(for: request)
        return try StreamingAPI.makeRequest(
            url: URL(string: "https://api.openai.com/v1/chat/completions")!,
            headers: ["Authorization": "Bearer \(apiKey)"],
            body: [
                "model": LLMEngine.openai.modelId,
                "stream": true,
                // gpt-5 系列是 reasoning model，壓低 effort 避免每次多等好幾秒。
                "reasoning_effort": "low",
                "messages": [
                    ["role": "system", "content": prompt.system],
                    ["role": "user", "content": prompt.user]
                ]
            ]
        )
    }

    static func parse(_ payload: String) -> StreamChunk {
        if payload == "[DONE]" { return .done }
        guard let obj = StreamingAPI.jsonObject(payload),
              let choices = obj["choices"] as? [[String: Any]],
              let delta = choices.first?["delta"] as? [String: Any],
              let text = delta["content"] as? String, !text.isEmpty else { return .ignore }
        return .text(text)
    }
}

// MARK: - Gemini

struct GeminiProvider: StreamingTranslationProvider {
    let apiKey: String
    var session: URLSession = .shared

    func makeURLRequest(for request: TranslationRequest) throws -> URLRequest {
        let prompt = PromptBuilder.build(for: request)
        let model = LLMEngine.gemini.modelId
        return try StreamingAPI.makeRequest(
            url: URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(model):streamGenerateContent?alt=sse")!,
            headers: ["x-goog-api-key": apiKey],
            body: [
                "system_instruction": ["parts": [["text": prompt.system]]],
                "contents": [["role": "user", "parts": [["text": prompt.user]]]],
                // thinkingBudget=0：Gemini 2.5 預設會「思考」，多 1–3 秒延遲，翻譯用不到。
                "generationConfig": [
                    "maxOutputTokens": StreamingAPI.maxOutputTokens,
                    "thinkingConfig": ["thinkingBudget": 0]
                ]
            ]
        )
    }

    static func parse(_ payload: String) -> StreamChunk {
        guard let obj = StreamingAPI.jsonObject(payload) else { return .ignore }
        if let feedback = obj["promptFeedback"] as? [String: Any],
           let reason = feedback["blockReason"] as? String, !reason.isEmpty {
            return .failure(.apiError(status: 400))
        }
        guard let candidates = obj["candidates"] as? [[String: Any]],
              let content = candidates.first?["content"] as? [String: Any],
              let parts = content["parts"] as? [[String: Any]] else { return .ignore }
        let text = parts.compactMap { $0["text"] as? String }.joined()
        return text.isEmpty ? .ignore : .text(text)
    }
}

// MARK: - Routing

/// 每次翻譯時讀取「目前選的引擎」與 key，切換設定後立即生效、不需重開 App。
/// orchestrator / hover / voice / 選單列剪貼簿翻譯都共用這個 provider。
final class EngineRoutingProvider: TranslationProvider, @unchecked Sendable {
    private let engineResolver: @Sendable () -> LLMEngine
    private let keys: LLMKeys
    private let session: URLSession

    init(
        engine: @escaping @Sendable () -> LLMEngine = { EngineSelection.current },
        keys: LLMKeys = LLMKeys(),
        session: URLSession = .shared
    ) {
        self.engineResolver = engine
        self.keys = keys
        self.session = session
    }

    func resolve() throws -> TranslationProvider {
        let engine = engineResolver()
        if engine == .claudeCLI { return ClaudeCLIProvider() }
        guard let key = keys.key(for: engine) else { throw TranslationError.noApiKey }
        switch engine {
        case .anthropic: return AnthropicProvider(apiKey: key, session: session)
        case .openai:    return OpenAIProvider(apiKey: key, session: session)
        case .gemini:    return GeminiProvider(apiKey: key, session: session)
        case .claudeCLI: return ClaudeCLIProvider()
        }
    }

    func translate(_ request: TranslationRequest) async throws -> TranslationResult {
        try await resolve().translate(request)
    }

    func translateStreaming(_ request: TranslationRequest) -> AsyncThrowingStream<String, Error> {
        do {
            return try resolve().translateStreaming(request)
        } catch {
            return AsyncThrowingStream { $0.finish(throwing: error) }
        }
    }
}

/// 目前選的引擎，存在 UserDefaults（key: `llmEngine`）。可從任何 actor 讀取。
enum EngineSelection {
    static let defaultsKey = "llmEngine"

    static var current: LLMEngine {
        UserDefaults.standard.string(forKey: defaultsKey).flatMap(LLMEngine.init(rawValue:)) ?? .default
    }
}
