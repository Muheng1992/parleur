import Foundation

// CONTEXT: Keyword-trigger matching (lorebook-style). When the source
// contains a trigger keyword, the matching rule is injected into the
// system prompt as an "ACTIVE RULES" block.
//
// This file is the matcher (pure decision); TriggerPacks.swift carries
// the per-target-tag rule data.
//
// AI-INVARIANT: pure stdlib (Foundation only). No URLSession. No SwiftUI.
// The future RemoteCatalog will publish overrides at runtime; that lives
// in CatalogAccess, not here.

/// One (keywords → rule body) entry inside a Pack.
struct TriggerEntry: Equatable {
    /// Stable id used by the eval harness for reporting. Renaming breaks
    /// reproducibility.
    let id: String
    /// Keywords that fire this entry. Default-case-insensitive substring
    /// match (mirrors Go's `strings.Contains` semantics).
    let keywords: [String]
    /// Rule body injected verbatim when any keyword fires.
    let body: String
    /// Set true to skip lower-cased compare. Reserved for future use.
    let caseSensitive: Bool

    init(id: String, keywords: [String], body: String, caseSensitive: Bool = false) {
        self.id = id
        self.keywords = keywords
        self.body = body
        self.caseSensitive = caseSensitive
    }
}

/// Per-targetTag rule pack. Bundled in TriggerPacks.swift; later phases
/// can override via a remote `/catalog/glossary` endpoint.
struct TriggerPack: Equatable {
    let targetTag: String
    let version: Int
    let entries: [TriggerEntry]
}

enum TriggerMatcher {

    /// Scan `source` for any keyword in `pack`; return the concatenated
    /// rule bodies separated by a blank line. Empty source or empty pack
    /// returns "". Each entry fires at most once even when multiple of
    /// its keywords match, deduplicated by id.
    static func match(_ pack: TriggerPack, source: String) -> String {
        guard !source.isEmpty, !pack.entries.isEmpty else { return "" }
        let lowSource = source.lowercased()
        var fired: [String] = []
        var seen = Set<String>()
        for e in pack.entries {
            if seen.contains(e.id) { continue }
            for kw in e.keywords where matches(source: source, lowSource: lowSource, keyword: kw, caseSensitive: e.caseSensitive) {
                seen.insert(e.id)
                fired.append(e.body)
                break
            }
        }
        return fired.joined(separator: "\n\n")
    }

    /// Packages whatever fired into the labelled block the prompt
    /// renderer concatenates between the per-language hard constraints
    /// and the natural-voice guide. Returns "" when nothing fired so the
    /// caller emits no extra block.
    ///
    /// Layers official + user-custom entries. Official entries the user
    /// has toggled off via the Vocabulary tab are filtered out. Custom
    /// entries come AFTER official so multi-fire still works (both can
    /// inject when both have matching keywords).
    static func dynamicRulesBlock(targetTag: String, source: String) -> String {
        let entries = CustomTriggerStore.snapshot()
            .enabledEntries(forTarget: targetTag)
        let merged = TriggerPack(targetTag: targetTag, version: 0, entries: entries)
        let matched = match(merged, source: source)
        if matched.isEmpty { return "" }
        return "\nACTIVE RULES (matched from your source — apply only when relevant; ignore if context disagrees):\n" + matched
    }

    private static func matches(
        source: String,
        lowSource: String,
        keyword: String,
        caseSensitive: Bool
    ) -> Bool {
        guard !keyword.isEmpty else { return false }
        if caseSensitive {
            return source.contains(keyword)
        }
        return lowSource.contains(keyword.lowercased())
    }
}
