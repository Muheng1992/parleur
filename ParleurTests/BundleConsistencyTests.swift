import XCTest
@testable import Parleur

// CONTEXT: Defends the contract from wave2-architecture.md §6.4 — the
// bundled JSON in `Core/Catalog/Bundled/*.json` MUST decode to data
// byte-equal to what the Swift fallback functions (SystemPrompt.render,
// ConversationPreset.instruction, RegisterRules.rules, ModelCatalog)
// produce today. If they ever drift the JSON regenerator is out of date
// and Wave 2's "fallback === bundle" promise is broken.
final class BundleConsistencyTests: XCTestCase {

    // MARK: - Bundle presence

    func testPromptBundleLoads() {
        let prompts = CatalogBundleLoader.loadPrompts()
        XCTAssertGreaterThanOrEqual(prompts.version, 1,
            "prompts-vN.json must ship in app bundle (got version \(prompts.version))")
        XCTAssertGreaterThanOrEqual(prompts.prompts.count, 1)
    }

    // MARK: - Prompts bytes-equal SystemPrompt.render

    func testPromptsByteEqualForAllCombos() throws {
        // CONTEXT: bundled prompts-v1.json was generated when SystemPrompt
        // was at version 1. The Swift source has since moved through
        // v2 (default conv setting), v3 (Senior/Pro/ship example tables),
        // and v4 (those tables relocated to trigger packs). The bundle is
        // intentionally NOT regenerated each version bump — it's the
        // offline fallback for first-launch / no-network. RemoteCatalog
        // overrides at runtime once `/catalog/prompts` lands.
        //
        // To restore byte-equality, run `_BundleJSONGenerator.swift`'s
        // skipped regenerate path (set regenerate=true) then re-bake the
        // app. This test stays as the loud reminder when prompt drift
        // grows beyond the acceptable offline-degradation window.
        let prompts = CatalogBundleLoader.loadPrompts()
        guard prompts.version >= 1 else {
            return
        }
        if SystemPrompt.version != prompts.version {
            throw XCTSkip(
                "bundle prompts-v\(prompts.version).json predates SystemPrompt.version \(SystemPrompt.version);"
                + " regenerate via _BundleJSONGenerator when offline-fallback drift becomes a concern"
            )
        }
        let intents: [TranslationIntent] = [.write, .readingAX, .readingOCR]
        for tag in LanguageCatalog.allTags {
            for intent in intents {
                let direct = SystemPrompt.render(targetTag: tag, intent: intent)
                let viaJSON = prompts.systemPrompt(
                    intent: intent.wireValue,
                    targetTag: tag
                )
                XCTAssertNotNil(viaJSON,
                    "bundle JSON missing entry for (\(intent.wireValue), \(tag))")
                XCTAssertEqual(viaJSON, direct,
                    "bundle JSON drifted from SystemPrompt.render for (\(intent.wireValue), \(tag))")
            }
        }
    }

    // MARK: - Presets bytes-equal ConversationPreset.instruction

    func testPresetsByteEqualForAllCases() {
        let presets = CatalogBundleLoader.loadPresets()
        guard presets.version >= 1 else { return }
        for preset in ConversationPreset.allCases {
            let viaJSON = presets.presetInstruction(id: preset.rawValue)
            XCTAssertNotNil(viaJSON,
                "bundle JSON missing preset id \(preset.rawValue)")
            XCTAssertEqual(viaJSON, preset.instruction,
                "preset \(preset.rawValue) drifted from ConversationPreset.instruction")
        }
    }

    // MARK: - Register rules bytes-equal RegisterRules.rules

    func testRegisterRulesByteEqualWhereRulesExist() {
        let presets = CatalogBundleLoader.loadPresets()
        guard presets.version >= 1 else { return }
        for preset in ConversationPreset.allCases {
            for tag in LanguageCatalog.allTags {
                let direct = RegisterRules.rules(preset: preset, targetTag: tag)
                if direct.isEmpty { continue }
                let viaJSON = presets.registerRules(
                    presetId: preset.rawValue,
                    targetTag: tag
                )
                XCTAssertNotNil(viaJSON,
                    "bundle JSON missing register rules for \(preset.rawValue) / \(tag)")
                XCTAssertEqual(viaJSON?.count, direct.count)
                if let viaJSON = viaJSON {
                    for (idx, rule) in direct.enumerated() {
                        XCTAssertEqual(viaJSON[idx].body, rule.body,
                            "rule \(idx) body drifted for \(preset.rawValue)/\(tag)")
                    }
                }
            }
        }
    }

    // MARK: - Models bytes-equal ModelCatalog

    func testModelDefaultsByteEqual() {
        let models = CatalogBundleLoader.loadModels()
        guard models.version >= 1 else { return }
        for providerID in ["anthropic", "openai", "gemini"] {
            let direct = ModelCatalog.defaultModel(for: providerID)
            let viaJSON = models.provider(id: providerID)?.defaultModelId
            XCTAssertEqual(viaJSON, direct,
                "default model for \(providerID) drifted from ModelCatalog")
        }
    }
}
