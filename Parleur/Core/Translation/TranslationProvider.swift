import Foundation

// AI-INVARIANT: Domain-layer protocol + value types. No URLSession, no
// AppKit, no concrete network code. Implementations live alongside this
// file — see APIProviders.swift (Anthropic / OpenAI / Gemini) and
// ClaudeCLIProvider.swift.

/// How the source text was obtained and what register the output should
/// land in. Shapes the system prompt the provider is handed.
enum TranslationIntent: Sendable, Equatable {
    /// Write mode (⌘⇧T). Register / formality / honorifics are determined
    /// entirely by the user's active conversation setting (if any) — the
    /// base prompt is register-neutral and relies on <conversation-setting>
    /// at the user message level for all tone control.
    case write
    /// Text pulled from the screen for hover-reading. May have minor
    /// extraction artefacts (e.g. whitespace); translate for readability.
    case readingAX
    /// Text extracted by Vision OCR. Likely contains recognition errors —
    /// broken characters, spurious line breaks, wrong glyphs. Reconstruct
    /// intended meaning before translating.
    case readingOCR
    /// Whisper-transcribed dictation (按住 Fn 語音輸入)。Voice prompt 會多
    /// 一段濾掉口語的虛詞 (嗯/呃/啦)、自我修正、髒話、Whisper 幻覺 token，
    /// 再 re-express 成目標語言。
    case voice
}

struct TranslationRequest {
    let text: String
    let targetTag: String
    let intent: TranslationIntent
    /// Optional neighbouring paragraph surfaced as <context-before> in the
    /// user message. Lets the model pick up pronouns, tone, and terminology
    /// from the paragraph immediately preceding the target.
    let contextBefore: String?
    /// Optional neighbouring paragraph after the target.
    let contextAfter: String?
    /// Free-form "who am I writing to / what's the situation" instruction,
    /// surfaced in a <conversation-setting> tag placed immediately before
    /// <source>. Empty / nil → nothing injected.
    let conversationSetting: String?
    /// Active built-in `ConversationPreset` the user picked. Resolved on
    /// the @MainActor at request-construction time and carried down to
    /// providers (which run off-main). Used to look up per-(preset,
    /// targetTag) realisation rules in `RegisterRules`. Nil when the user
    /// typed a custom setting that doesn't match any preset.
    let preset: ConversationPreset?

    init(
        text: String,
        targetTag: String,
        intent: TranslationIntent = .write,
        contextBefore: String? = nil,
        contextAfter: String? = nil,
        conversationSetting: String? = nil,
        preset: ConversationPreset? = nil
    ) {
        self.text = text
        self.targetTag = targetTag
        self.intent = intent
        self.contextBefore = contextBefore
        self.contextAfter = contextAfter
        self.conversationSetting = conversationSetting
        self.preset = preset
    }
}

struct TranslationResult {
    let translatedText: String
}

protocol TranslationProvider {
    func translate(_ request: TranslationRequest) async throws -> TranslationResult
    /// Yields the translated text in incremental deltas as the model emits
    /// them. Each yield is the NEXT chunk, not cumulative — callers append.
    /// Override for true SSE streaming; the protocol-extension default
    /// wraps `translate` as a single-yield stream so non-streaming
    /// providers and test fakes work unchanged.
    func translateStreaming(_ request: TranslationRequest) -> AsyncThrowingStream<String, Error>
}

extension TranslationProvider {
    func translateStreaming(_ request: TranslationRequest) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let result = try await translate(request)
                    continuation.yield(result.translatedText)
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { @Sendable _ in task.cancel() }
        }
    }
}
