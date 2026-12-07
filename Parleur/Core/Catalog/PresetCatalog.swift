import Foundation

// CONTEXT: Wave 2 — pure value type for the /catalog/presets payload.
// Lives in the Domain layer (Foundation only). See wave2-architecture.md §4.3.
//
// AI-INVARIANT: The `PresetEntry.id` MUST equal `ConversationPreset.rawValue`
// for every built-in case. CatalogAccess relies on this 1:1 mapping when
// looking up the override for a given enum-typed preset. Tests in
// `BundleConsistencyTests` assert the equality.
struct PresetCatalog: Codable, Equatable, Sendable {
    let version: Int
    let generatedAt: Date
    let presets: [PresetEntry]
    let registerRules: [RegisterRuleEntry]

    struct PresetEntry: Codable, Equatable, Sendable {
        /// Matches `ConversationPreset.rawValue` (e.g. "intimate", "manager").
        let id: String
        let displayLabel: String
        /// Group label ("Personal" / "Work" / "Respectful" / "Formal").
        let group: String
        /// Free-form text written into `<conversation-setting>`.
        let instruction: String

        enum CodingKeys: String, CodingKey {
            case id
            case displayLabel = "display_label"
            case group
            case instruction
        }
    }

    struct RegisterRuleEntry: Codable, Equatable, Sendable {
        let presetId: String
        /// BCP 47 tag — these rules are scoped to (preset, target language).
        let targetTag: String
        let rules: [Rule]

        struct Rule: Codable, Equatable, Sendable {
            /// "use" | "avoid" | "prefer" | "note" — maps to
            /// `RegisterRule.Kind` via `toLocal()`.
            let kind: String
            let body: String
        }

        enum CodingKeys: String, CodingKey {
            case presetId = "preset_id"
            case targetTag = "target_tag"
            case rules
        }
    }

    enum CodingKeys: String, CodingKey {
        case version
        case generatedAt = "generated_at"
        case presets
        case registerRules = "register_rules"
    }

    static let empty = PresetCatalog(
        version: 0,
        generatedAt: Date(timeIntervalSince1970: 0),
        presets: [],
        registerRules: []
    )

    func presetInstruction(id: String) -> String? {
        for entry in presets where entry.id == id {
            return entry.instruction
        }
        return nil
    }

    /// Returns rules for (presetId, targetTag), or nil if no entry.
    /// `nil` (not just `[]`) signals "no remote entry, fall back to bundle"
    /// so an explicitly empty rule list from the server is still respected.
    func registerRules(presetId: String, targetTag: String) -> [RegisterRuleEntry.Rule]? {
        for entry in registerRules
            where entry.presetId == presetId && entry.targetTag == targetTag {
            return entry.rules
        }
        return nil
    }
}

/// Maps a wire-side rule kind string into the local `RegisterRule.Kind`.
/// Unknown strings degrade to `.note` rather than crashing — server may
/// add new kinds in future versions and Mac shouldn't hard-fail on those.
extension String {
    func toRegisterRuleKind() -> RegisterRule.Kind {
        switch self {
        case "use":    return .use
        case "avoid":  return .avoid
        case "prefer": return .prefer
        case "note":   return .note
        default:       return .note
        }
    }
}
