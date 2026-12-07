import Foundation

struct TranslationRecord: Codable, Identifiable, Equatable {
    let id: UUID
    let timestamp: Date
    let sourceText: String
    let targetText: String
    let targetTag: String
    let model: String
    let provider: String
    let durationMs: Int
    let sourceApp: String?
    let errorMessage: String?
    /// `"write"` for the ⌘⇧T flow, `"reading-ax"` / `"reading-ocr"` for the
    /// hover pipeline, nil for pre-telemetry records already on disk. Optional
    /// so legacy `history.json` rows decode cleanly and records with nil
    /// `mode` omit the JSON key (preserving the v1 on-disk schema bytes).
    let mode: String?
    /// The write-mode conversation setting in effect when this record was
    /// produced (empty / nil = no setting was active). Used by
    /// `ParagraphPlanner` as part of the cache key so switching presets or
    /// tweaking the instruction text invalidates cached paragraph
    /// translations — a "朋友" casual rendering shouldn't be reused for
    /// "客戶" even if source + target tag + register all match.
    let conversationSetting: String?
    /// Which bundled prompt catalog version was active when this
    /// record was produced. ParagraphPlanner uses this as part of the
    /// cache key — a prompt catalog update bumps the version and
    /// the next translate misses the cache so the user sees the new
    /// prompt's output. Optional/nil for legacy records (treated as
    /// "unknown version" and matches any required version when the
    /// caller doesn't pass `requirePromptsVersion`).
    let promptsVersion: Int?

    var isSuccess: Bool { errorMessage == nil }
    var isHover: Bool {
        guard let mode else { return false }
        return mode.hasPrefix("reading-")
    }

    // WHY explicit init with defaults: keeps every existing call site
    // (tests + orchestrator paths that haven't been updated yet) source-
    // compatible, so additions stay additive.
    init(
        id: UUID,
        timestamp: Date,
        sourceText: String,
        targetText: String,
        targetTag: String,
        model: String,
        provider: String,
        durationMs: Int,
        sourceApp: String?,
        errorMessage: String?,
        mode: String? = nil,
        conversationSetting: String? = nil,
        promptsVersion: Int? = nil
    ) {
        self.id = id
        self.timestamp = timestamp
        self.sourceText = sourceText
        self.targetText = targetText
        self.targetTag = targetTag
        self.model = model
        self.provider = provider
        self.durationMs = durationMs
        self.sourceApp = sourceApp
        self.errorMessage = errorMessage
        self.mode = mode
        self.conversationSetting = conversationSetting
        self.promptsVersion = promptsVersion
    }

    // WHY: Pin JSON key names explicitly so on-disk history.json schema stays
    // stable even if fields are renamed in Swift. Tests assert these keys.
    enum CodingKeys: String, CodingKey {
        case id
        case timestamp
        case sourceText
        case targetText
        case targetTag
        case model
        case provider
        case durationMs
        case sourceApp
        case errorMessage
        case mode
        case conversationSetting
        case promptsVersion
    }
}
