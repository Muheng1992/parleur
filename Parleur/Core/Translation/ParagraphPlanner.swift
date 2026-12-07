import Foundation

/// Splits the captured text into paragraphs and decides which ones still need
/// a fresh API call. A paragraph qualifies as "already translated" if its
/// exact text (whitespace-trimmed) appears as a past `targetText` in history
/// for the same target tag — that means the user translated INTO this text
/// before, so we keep it as-is. A paragraph qualifies as "cached" if its text
/// matches a past `sourceText` in history — we reuse the stored translation.
/// Everything else goes to the provider.
enum ParagraphPlanner {
    struct Segment: Equatable {
        enum Kind: Equatable {
            case cachedTranslation(String)  // past sourceText → reuse past targetText
            case alreadyTranslated          // paragraph already equals a past targetText
            case needsTranslation
            case blank                      // empty / whitespace-only line, preserve position
        }
        let original: String
        let kind: Kind
    }

    /// Split text into paragraph units. Uses `\n` as the delimiter — good for
    /// Word, Notion, most editors. Preserves empty lines for positional
    /// fidelity on reassembly.
    static func split(_ text: String) -> [String] {
        text.components(separatedBy: "\n")
    }

    static func plan(
        paragraphs: [String],
        history: [TranslationRecord],
        targetTag: String,
        requireConversationSetting: String? = nil,
        requirePromptsVersion: Int? = nil
    ) -> [Segment] {
        // WHY (target-only "already translated" rule): a paragraph is left
        // as-is when its text matches a past TARGET text (for any target
        // language) — that means it's a known translation output. A paragraph
        // that only matches past SOURCE texts is NOT auto-skipped: if the
        // user is now translating to a different language, the old source
        // still needs fresh translation for the new target.
        //
        // Example of the bug this fixes: user translates "Hello" → "こんにちは"
        // for tag=ja. Next day they select "Hello" again with tag=fr. The
        // prior dual-key approach skipped "Hello" entirely (since it appeared
        // as a past source) and left the English unchanged; now we correctly
        // send it to the provider and get "Bonjour" for fr.
        //
        // WHY `requireConversationSetting`: the active conversation setting
        // (preset or custom) reshapes register, honorifics, tone. The same
        // source sentence translated under "friend" vs "client" should not
        // share a cache entry — callers pass the current setting and only
        // records whose recorded setting matches will be reused.
        // `nil` / empty is treated as "no setting"; records whose setting
        // was also nil/empty match that case. Normalisation trims whitespace
        // and coerces nil ↔ "" so the equality check is stable.
        let requiredSetting = Self.normalizeSetting(requireConversationSetting)

        // WHY `requirePromptsVersion`: when the catalog publishes a new
        // prompt version, paragraphs translated under v(N-1) must miss the
        // cache so the user sees the new prompt's output. `nil` (caller
        // doesn't care) → version is ignored; non-nil → only records whose
        // recorded `promptsVersion == required` qualify. Legacy records
        // (recorded before the field existed, `promptsVersion == nil`) are
        // treated as version 0 and only match when caller explicitly asks
        // for version 0.
        var sourceLookup: [String: String] = [:]       // sourceText → targetText (CURRENT targetTag only)
        var anyTagTargets: Set<String> = []            // targetText strings across ALL tags
        for record in history {
            guard record.errorMessage == nil else { continue }
            let srcKey = record.sourceText.trimmingCharacters(in: CharacterSet.whitespaces)
            let tgtKey = record.targetText.trimmingCharacters(in: CharacterSet.whitespaces)
            if !tgtKey.isEmpty { anyTagTargets.insert(tgtKey) }
            if record.targetTag == targetTag && !srcKey.isEmpty {
                let recordSetting = Self.normalizeSetting(record.conversationSetting)
                if recordSetting != requiredSetting {
                    continue
                }
                if let required = requirePromptsVersion {
                    let recorded = record.promptsVersion ?? 0
                    if recorded != required {
                        continue
                    }
                }
                sourceLookup[srcKey] = record.targetText
            }
        }

        return paragraphs.map { para in
            let trimmed = para.trimmingCharacters(in: CharacterSet.whitespaces)
            if trimmed.isEmpty {
                return Segment(original: para, kind: .blank)
            }
            // Exact source→target for the CURRENT tag: reuse the cached
            // translation. Wins over the "known target, leave alone" path
            // because we have a specific translation to offer.
            if let cached = sourceLookup[trimmed] {
                return Segment(original: para, kind: .cachedTranslation(cached))
            }
            // Seen as a past TARGET for any tag: it's a prior translation
            // output, don't re-translate. Sources of other tags do NOT hit
            // this — they go to `.needsTranslation` so a target switch
            // produces fresh output.
            if anyTagTargets.contains(trimmed) {
                return Segment(original: para, kind: .alreadyTranslated)
            }
            return Segment(original: para, kind: .needsTranslation)
        }
    }

    /// Normalises a conversation setting for equality comparison. Treats nil
    /// and empty/whitespace-only strings as equivalent ("no setting"), so a
    /// run with the user having cleared the setting can still reuse earlier
    /// "no setting" cache entries.
    private static func normalizeSetting(_ s: String?) -> String {
        (s ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Count how many paragraphs actually need an API call.
    static func uncachedCount(_ segments: [Segment]) -> Int {
        segments.filter { if case .needsTranslation = $0.kind { return true } else { return false } }.count
    }

    /// Reassemble the final text from segments, substituting translations for
    /// needsTranslation kinds using the indexed translations dict.
    static func reassemble(
        segments: [Segment],
        translations: [Int: String]
    ) -> String {
        let parts = segments.enumerated().map { (i, seg) -> String in
            switch seg.kind {
            case .blank, .alreadyTranslated:
                return seg.original
            case .cachedTranslation(let cached):
                return cached
            case .needsTranslation:
                return translations[i] ?? seg.original
            }
        }
        return parts.joined(separator: "\n")
    }
}
