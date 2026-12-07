import XCTest
@testable import Parleur

// CONTEXT: CatalogAccess is a pure facade — every read goes through
// `BundledCatalog.snapshot()`. To exercise the lookup priority
// in tests we install a known snapshot via `BundledCatalog.install`
// before each case and restore the bundle baseline at teardown so other
// tests aren't affected.
final class CatalogAccessTests: XCTestCase {
    private var savedSnapshot: CatalogSnapshot!

    override func setUp() {
        super.setUp()
        savedSnapshot = BundledCatalog.snapshot()
    }

    override func tearDown() {
        // Restore whatever snapshot was live before this test mutated it.
        BundledCatalog.install(savedSnapshot)
        super.tearDown()
    }

    // MARK: - Remote present → use remote

    func testSystemPromptUsesRemoteWhenPresent() {
        let snap = makeSnapshot(promptOverrides: [
            ("write", "ja", "REMOTE-OVERRIDE-JA-WRITE")
        ])
        BundledCatalog.install(snap)
        let result = CatalogAccess.systemPrompt(intent: .write, targetTag: "ja", source: "")
        XCTAssertEqual(result, "REMOTE-OVERRIDE-JA-WRITE")
    }

    func testPresetInstructionUsesRemoteWhenPresent() {
        let snap = makeSnapshot(presetOverrides: [("manager", "REMOTE-MANAGER")])
        BundledCatalog.install(snap)
        let result = CatalogAccess.presetInstruction(.manager)
        XCTAssertEqual(result, "REMOTE-MANAGER")
    }

    func testRegisterRulesUsesRemoteWhenPresent() {
        let snap = makeSnapshot(registerOverrides: [
            ("client", "ja", [
                PresetCatalog.RegisterRuleEntry.Rule(kind: "use", body: "REMOTE-RULE")
            ])
        ])
        BundledCatalog.install(snap)
        let result = CatalogAccess.registerRules(preset: .client, targetTag: "ja")
        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(result.first?.kind, .use)
        XCTAssertEqual(result.first?.body, "REMOTE-RULE")
    }

    // MARK: - Remote missing → fall back to bundle (Swift fallback)

    func testSystemPromptFallsBackToSwiftWhenRemoteEmpty() {
        // Force an empty PromptCatalog (no overrides for ja/write).
        BundledCatalog.install(CatalogSnapshot(
            prompts: .empty,
            presets: .empty,
            models: .empty
        ))
        let result = CatalogAccess.systemPrompt(intent: .write, targetTag: "ja", source: "")
        XCTAssertEqual(result, SystemPrompt.render(targetTag: "ja", intent: .write))
    }

    func testPresetInstructionFallsBackToEnumWhenRemoteEmpty() {
        BundledCatalog.install(CatalogSnapshot(
            prompts: .empty, presets: .empty, models: .empty))
        let result = CatalogAccess.presetInstruction(.client)
        XCTAssertEqual(result, ConversationPreset.client.instruction)
    }

    func testRegisterRulesFallsBackToBundleWhenRemoteEmpty() {
        BundledCatalog.install(CatalogSnapshot(
            prompts: .empty, presets: .empty, models: .empty))
        let result = CatalogAccess.registerRules(preset: .client, targetTag: "ja")
        let expected = RegisterRules.rules(preset: .client, targetTag: "ja")
        XCTAssertEqual(result.count, expected.count)
        XCTAssertEqual(result.first?.body, expected.first?.body)
    }

    // MARK: - Equivalence across multiple (intent, tag) combos

    /// Verifies the Swift fallback path stays byte-equivalent to itself
    /// for at least 3 (intent × tag) pairs — the primary defense against
    /// silent prompt drift between Swift code and what callers see.
    func testFallbackEquivalenceAcrossMultipleCombos() {
        BundledCatalog.install(CatalogSnapshot(
            prompts: .empty, presets: .empty, models: .empty))
        let combos: [(TranslationIntent, String)] = [
            (.write, "zh-Hant"),
            (.readingAX, "ja"),
            (.readingOCR, "ko")
        ]
        for (intent, tag) in combos {
            let viaFacade = CatalogAccess.systemPrompt(intent: intent, targetTag: tag, source: "")
            let direct = SystemPrompt.render(targetTag: tag, intent: intent)
            XCTAssertEqual(viaFacade, direct,
                "facade fallback drifted from SystemPrompt.render for \(intent) \(tag)")
        }
    }

    // MARK: - Snapshot factory

    private func makeSnapshot(
        promptOverrides: [(String, String, String)] = [],
        presetOverrides: [(String, String)] = [],
        registerOverrides: [(String, String, [PresetCatalog.RegisterRuleEntry.Rule])] = []
    ) -> CatalogSnapshot {
        let prompts = PromptCatalog(
            version: 1,
            generatedAt: Date(timeIntervalSince1970: 0),
            prompts: promptOverrides.map { (intent, tag, body) in
                PromptCatalog.PromptEntry(
                    intent: intent,
                    targetTag: tag,
                    systemPrompt: body,
                    checksum: "stub"
                )
            },
            wrapTemplate: PromptCatalog.WrapTemplate(version: 1, spec: "")
        )
        let presets = PresetCatalog(
            version: 1,
            generatedAt: Date(timeIntervalSince1970: 0),
            presets: presetOverrides.map { (id, body) in
                PresetCatalog.PresetEntry(
                    id: id,
                    displayLabel: id.capitalized,
                    group: "Work",
                    instruction: body
                )
            },
            registerRules: registerOverrides.map { (preset, tag, rules) in
                PresetCatalog.RegisterRuleEntry(
                    presetId: preset,
                    targetTag: tag,
                    rules: rules
                )
            }
        )
        return CatalogSnapshot(prompts: prompts, presets: presets, models: .empty)
    }
}
