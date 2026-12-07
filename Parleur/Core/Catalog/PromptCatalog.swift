import Foundation

// CONTEXT: Wave 2 — pure value type for the /catalog/prompts payload.
// Lives in the Domain layer (Foundation only). Never depends on URLSession,
// SwiftUI, or KeychainStore — see wave2-architecture.md §7.2.
//
// AI-INVARIANT: The Codable shape MUST match the server-side
// `internal/catalog/prompts.go` DTO byte-for-byte. The bundled
// `Bundled/prompts-v1.json` and any disk-cached `prompts.json` decode
// through this same type.
struct PromptCatalog: Codable, Equatable, Sendable {
    let version: Int
    let generatedAt: Date
    let prompts: [PromptEntry]
    let wrapTemplate: WrapTemplate

    struct PromptEntry: Codable, Equatable, Sendable {
        /// Wire-value: "write" | "reading-ax" | "reading-ocr"
        let intent: String
        /// BCP 47 tag, matches `LanguageCatalog.allTags`.
        let targetTag: String
        let systemPrompt: String
        /// sha256-base64 of `systemPrompt`. Server provides; client doesn't
        /// re-verify because the whole-payload ETag already covers integrity.
        let checksum: String

        enum CodingKeys: String, CodingKey {
            case intent
            case targetTag = "target_tag"
            case systemPrompt = "system_prompt"
            case checksum
        }
    }

    /// Documentary spec describing the layered XML/tag structure of the
    /// user message. The Mac client does NOT execute this — wrap logic
    /// stays in `SystemPrompt.wrap(...)`. Carried for audit / future use.
    struct WrapTemplate: Codable, Equatable, Sendable {
        let version: Int
        let spec: String
    }

    enum CodingKeys: String, CodingKey {
        case version
        case generatedAt = "generated_at"
        case prompts
        case wrapTemplate = "wrap_template"
    }

    /// Empty catalog used as a sentinel when neither bundle nor disk
    /// produced anything — ensures `version == 0` so any later bundle
    /// (v ≥ 1) wins on bootstrap.
    static let empty = PromptCatalog(
        version: 0,
        generatedAt: Date(timeIntervalSince1970: 0),
        prompts: [],
        wrapTemplate: WrapTemplate(version: 0, spec: "")
    )

    /// O(1) lookup helper. Caller is expected to call this on every
    /// translate; the dictionary is rebuilt lazily on first access via
    /// the cached snapshot held by `RemoteCatalog`.
    func systemPrompt(intent: String, targetTag: String) -> String? {
        // CONTEXT: linear scan is fine — entries.count ≈ 48 (16 langs × 3
        // intents). Building a dict per call would beat the per-trigger
        // latency budget anyway. If this ever grows past ~200 entries,
        // hoist a cached `[String: String]` keyed by "\(intent)|\(targetTag)".
        for entry in prompts {
            if entry.intent == intent && entry.targetTag == targetTag {
                return entry.systemPrompt
            }
        }
        return nil
    }
}

/// Wire-value mapping for `TranslationIntent`. Stable strings the server
/// understands; do NOT rename without coordinating with backend-catalog.
extension TranslationIntent {
    var wireValue: String {
        switch self {
        case .write:        return "write"
        case .readingAX:    return "reading-ax"
        case .readingOCR:   return "reading-ocr"
        case .voice:        return "voice"
        }
    }
}
