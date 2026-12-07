import Foundation

/// Outcome of a hover translation. `wasCacheHit` lets the session controller
/// decide whether to write this into history — we skip cache hits so a reader
/// drifting back over the same paragraphs does not duplicate records.
struct TranslationOutcome: Sendable {
    let text: String
    let wasCacheHit: Bool
}

/// Streaming variant of `TranslationOutcome`. The cache-hit decision is known
/// synchronously after the lookup; the deltas are then exposed as an async
/// stream the caller iterates to drive incremental UI updates.
struct TranslationStreamOutcome: Sendable {
    let stream: AsyncThrowingStream<String, Error>
    let wasCacheHit: Bool
}

/// Thin wrapper that translates a hover-captured block using the existing
/// `TranslationProvider` stack. Consults `HistoryStore` first so identical
/// paragraphs return instantly.
///
/// Recording policy lives in the session controller: it writes every network
/// round-trip (success and failure) to `HistoryStore` with `mode=reading-*`
/// so the Dashboard can show hover timing at a glance, and skips cache hits
/// so a reader drifting across re-hovered paragraphs does not multiply rows.
actor ReadTranslationService {
    private let provider: TranslationProvider
    private let cacheLookup: @Sendable (String, String) async -> String?

    init(
        provider: TranslationProvider,
        cacheLookup: @escaping @Sendable (String, String) async -> String? = ReadTranslationService.defaultCacheLookup
    ) {
        self.provider = provider
        self.cacheLookup = cacheLookup
    }

    /// Translate `text` into `targetTag`. Honors cooperative cancellation —
    /// the session controller calls `Task.cancel()` on the outstanding task
    /// when the user releases the modifier or moves to a new block.
    func translate(
        text: String,
        targetTag: String,
        intent: TranslationIntent = .readingAX
    ) async throws -> TranslationOutcome {
        if let cached = await cacheLookup(text, targetTag) {
            return TranslationOutcome(text: cached, wasCacheHit: true)
        }
        try Task.checkCancellation()
        let request = TranslationRequest(text: text, targetTag: targetTag, intent: intent)
        let result = try await provider.translate(request)
        return TranslationOutcome(text: result.translatedText, wasCacheHit: false)
    }

    /// Streaming variant. Cache hit returns a one-shot stream that yields the
    /// cached text and finishes — the session controller still iterates it so
    /// the success path is unified, but skips streaming UI for cached hits
    /// (`wasCacheHit == true`).
    func translateStreaming(
        text: String,
        targetTag: String,
        intent: TranslationIntent = .readingAX
    ) async throws -> TranslationStreamOutcome {
        if let cached = await cacheLookup(text, targetTag) {
            let stream = AsyncThrowingStream<String, Error> { continuation in
                continuation.yield(cached)
                continuation.finish()
            }
            return TranslationStreamOutcome(stream: stream, wasCacheHit: true)
        }
        try Task.checkCancellation()
        let request = TranslationRequest(text: text, targetTag: targetTag, intent: intent)
        let stream = provider.translateStreaming(request)
        return TranslationStreamOutcome(stream: stream, wasCacheHit: false)
    }

    // MARK: - Cache lookup (default: scan HistoryStore)

    /// Reuses the write-mode history as a read-mode cache. Any paragraph the
    /// user has translated before — whether via `⌘⇧T` or hover — can answer
    /// instantly next time.
    @Sendable static func defaultCacheLookup(text: String, targetTag: String) async -> String? {
        // Scan only the most recent 500 records per lookup. Users with a long
        // history shouldn't pay O(n) on every hover; 500 is well above the
        // LRU working set for a reading session.
        await MainActor.run {
            let scanLimit = 500
            let recent = HistoryStore.shared.records.prefix(scanLimit)
            return recent
                .first(where: { $0.sourceText == text && $0.targetTag == targetTag && $0.isSuccess })?
                .targetText
        }
    }
}
