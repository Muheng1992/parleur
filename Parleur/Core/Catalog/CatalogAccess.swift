import Foundation

// CONTEXT: Wave 2 — pure facade. Every site that needs a system prompt,
// preset instruction, register rule, or model list goes through here
// rather than reaching into `SystemPrompt` / `RegisterRules` /
// `ConversationPreset` / `ModelCatalog` directly. See §6.1.
//
// Lookup order: bundled JSON catalog (BundledCatalog) → Swift 內建的
// fallback 檔案（SystemPrompt / RegisterRules / ConversationPreset /
// ModelCatalog）。JSON 有對應 entry 就用 JSON，否則落回 Swift。
//
// AI-INVARIANT: This enum has NO state of its own. Callers may invoke from
// any actor — reads go through `BundledCatalog.snapshot()` which returns a
// Sendable value snapshot.
enum CatalogAccess {
    // MARK: - System prompts

    /// Prompt for (intent, targetTag, source). The remote catalog ships the
    /// BASELINE prompt (no triggers); the keyword-trigger pack runs locally
    /// against `source` and we append the dynamic-rules block to whichever
    /// baseline we end up using (remote vs bundle vs Swift fallback).
    /// Falls back to `SystemPrompt.render` when the remote catalog has no
    /// entry — happens on first launch before bundle JSON has been wired
    /// in, or for an unknown targetTag (e.g. a future language code the
    /// catalog doesn't yet cover).
    static func systemPrompt(intent: TranslationIntent, targetTag: String, source: String) -> String {
        let snap = BundledCatalog.snapshot()
        let dyn = TriggerMatcher.dynamicRulesBlock(targetTag: targetTag, source: source)
        if let remote = snap.prompts.systemPrompt(
            intent: intent.wireValue,
            targetTag: targetTag
        ) {
            // Remote baseline + locally-computed triggers. Keeps the
            // remote pipeline catalog-cacheable while triggers stay
            // per-request. Inject the block at the same position the
            // server-rendered prompt would have it: between the per-language
            // hard constraints and the natural-voice guide. Since the remote
            // string already has voice as the LAST block, we splice the dyn
            // block immediately above the voice guide marker.
            return injectDynamicAboveVoice(in: remote, dynamicRules: dyn)
        }
        return SystemPrompt.render(targetTag: targetTag, intent: intent, source: source)
    }

    /// Splice `dynamicRules` immediately before the "NATURAL VOICE" marker
    /// in `prompt`. If the marker is missing (defensive — old catalog
    /// payload?), append at the end. Keeps the recency-bias slot intact.
    private static func injectDynamicAboveVoice(in prompt: String, dynamicRules: String) -> String {
        guard !dynamicRules.isEmpty else { return prompt }
        let marker = "NATURAL VOICE"
        if let range = prompt.range(of: marker) {
            var out = prompt
            out.insert(contentsOf: dynamicRules + "\n", at: range.lowerBound)
            return out
        }
        return prompt + dynamicRules
    }

    // MARK: - Preset instructions

    /// Instruction text for a built-in preset. Custom presets always come
    /// from `PresetLibrary` (the user's edits ARE the source of truth);
    /// only built-ins flow through here so a server hot-fix can re-tune
    /// the recipient framing for one of the 12 built-ins.
    static func presetInstruction(_ preset: ConversationPreset) -> String {
        let snap = BundledCatalog.snapshot()
        if let remote = snap.presets.presetInstruction(id: preset.rawValue) {
            return remote
        }
        return preset.instruction
    }

    // MARK: - Register rules

    /// Per-(preset, target language) realisation rules. Returns whatever
    /// the remote provides if an entry exists; falls back to the bundled
    /// `RegisterRules.rules(...)` table when no remote entry is present.
    static func registerRules(
        preset: ConversationPreset,
        targetTag: String
    ) -> [RegisterRule] {
        let snap = BundledCatalog.snapshot()
        if let remoteRules = snap.presets.registerRules(
            presetId: preset.rawValue,
            targetTag: targetTag
        ) {
            // CONTEXT: an explicit empty list from server means "no rules
            // here on purpose"; we honor that and do NOT fall through to
            // the Swift fallback. If the server intends to leave the
            // entry undefined, it omits the entry entirely (returns nil
            // from `registerRules(presetId:targetTag:)`).
            return remoteRules.map { remote in
                RegisterRule(
                    kind: remote.kind.toRegisterRuleKind(),
                    body: remote.body
                )
            }
        }
        return RegisterRules.rules(preset: preset, targetTag: targetTag)
    }

    // MARK: - Models

    /// Default model id for a provider. Caller still bears the burden of
    /// ensuring the user actually has a key for this provider; this only
    /// answers "if I'm going to call <provider>, which model is the
    /// recommended pick today?".
    static func defaultModel(for provider: String) -> String {
        let snap = BundledCatalog.snapshot()
        if let remote = snap.models.provider(id: provider) {
            return remote.defaultModelId
        }
        return ModelCatalog.defaultModel(for: provider)
    }

    /// Returns true when the model the user is currently configured to
    /// use has been marked deprecated by the server. UI uses this to
    /// surface a banner without forcing a release.
    static func isDeprecated(provider: String, modelId: String) -> Bool {
        let snap = BundledCatalog.snapshot()
        guard let m = snap.models.model(provider: provider, id: modelId) else {
            return false
        }
        return m.deprecated
    }

    /// If the active model is deprecated, returns the recommended
    /// successor id (or nil if the server didn't supply one). Wave 2 UI
    /// only surfaces; auto-migration is Wave 3.
    static func deprecationReplacement(provider: String, modelId: String) -> String? {
        let snap = BundledCatalog.snapshot()
        guard let m = snap.models.model(provider: provider, id: modelId) else {
            return nil
        }
        return m.deprecationReplacementId
    }
}
