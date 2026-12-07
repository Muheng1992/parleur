import XCTest
import CryptoKit
@testable import Parleur

/// One-shot generator that emits the canonical bundle JSON for prompts /
/// presets / models from the Swift fallback sources. NOT a real test —
/// the function below is `XCTSkip`-gated by default. To regenerate:
///
///    1. Set `BUNDLE_JSON_OUT` env var to the absolute target dir,
///       e.g. `/path/to/mac/Parleur/Core/Catalog/Bundled/`.
///    2. Run only this test class.
///    3. Commit the resulting `prompts-v1.json`, `presets-v1.json`,
///       `models-v1.json`.
///
/// `BundleConsistencyTests` then enforces ongoing equality between
/// SystemPrompt/RegisterRules/etc and the committed JSON.
final class _BundleJSONGenerator: XCTestCase {
    static let promptsVersion = 1
    static let presetsVersion = 1
    static let modelsVersion = 1

    /// Wrap template spec — documentary only, mirrors the layered XML
    /// SystemPrompt.wrap(...) emits. Server-shipped value supersedes when
    /// catalog is fetched, but the bundle baseline carries this for
    /// audit / future spec refs.
    static let wrapTemplateSpec =
        "[<conversation-setting>] → [<recipient-spec>] → [<context-before>] → <source> → [<context-after>]"

    /// Re-runnable. Generates the three JSON files into the directory
    /// pointed to by env var BUNDLE_JSON_OUT. Skipped when the env var
    /// is unset (i.e. on every normal `xcodebuild test` run).
    func test_GenerateBundleJSON() throws {
        // Run-once generator — temporarily flip the guard to `true` to
        // regenerate, then commit the produced JSON files. Default state
        // (`false`) keeps this skipped on every CI run; we don't want to
        // be silently rewriting source files on test invocation.
        let regenerate = false
        guard regenerate else {
            throw XCTSkip("Set `regenerate = true` to rebuild bundle JSON")
        }
        // Hard-coded out path: this generator only ever writes one place
        // — the canonical bundle resources directory in source tree.
        let outDir = "\(URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().path)/Parleur/Core/Catalog/Bundled"
        let dirURL = URL(fileURLWithPath: outDir, isDirectory: true)
        try FileManager.default.createDirectory(
            at: dirURL,
            withIntermediateDirectories: true
        )

        try writePrompts(into: dirURL)
        try writePresets(into: dirURL)
        try writeModels(into: dirURL)
    }

    // MARK: - Prompts

    func writePrompts(into dir: URL) throws {
        var entries: [PromptCatalog.PromptEntry] = []
        let intents: [TranslationIntent] = [.write, .readingAX, .readingOCR]
        for tag in LanguageCatalog.allTags {
            for intent in intents {
                let body = SystemPrompt.render(targetTag: tag, intent: intent)
                let checksum = Self.sha256Base64(body)
                entries.append(PromptCatalog.PromptEntry(
                    intent: intent.wireValue,
                    targetTag: tag,
                    systemPrompt: body,
                    checksum: checksum
                ))
            }
        }
        let payload = PromptCatalog(
            version: Self.promptsVersion,
            generatedAt: Date(timeIntervalSince1970: 0),
            prompts: entries,
            wrapTemplate: PromptCatalog.WrapTemplate(
                version: Self.promptsVersion,
                spec: Self.wrapTemplateSpec
            )
        )
        try writeJSON(payload, name: "prompts-v\(Self.promptsVersion).json", into: dir)
    }

    // MARK: - Presets

    func writePresets(into dir: URL) throws {
        let presets = ConversationPreset.allCases.map { p in
            PresetCatalog.PresetEntry(
                id: p.rawValue,
                displayLabel: p.displayLabel,
                group: p.group.rawValue,
                instruction: p.instruction
            )
        }
        var registerEntries: [PresetCatalog.RegisterRuleEntry] = []
        for preset in ConversationPreset.allCases {
            for tag in LanguageCatalog.allTags {
                let rules = RegisterRules.rules(preset: preset, targetTag: tag)
                if rules.isEmpty { continue }
                let mapped = rules.map { r in
                    PresetCatalog.RegisterRuleEntry.Rule(
                        kind: Self.kindString(r.kind),
                        body: r.body
                    )
                }
                registerEntries.append(PresetCatalog.RegisterRuleEntry(
                    presetId: preset.rawValue,
                    targetTag: tag,
                    rules: mapped
                ))
            }
        }
        let payload = PresetCatalog(
            version: Self.presetsVersion,
            generatedAt: Date(timeIntervalSince1970: 0),
            presets: presets,
            registerRules: registerEntries
        )
        try writeJSON(payload, name: "presets-v\(Self.presetsVersion).json", into: dir)
    }

    // MARK: - Models

    func writeModels(into dir: URL) throws {
        let providers: [ModelCatalogV2.Provider] = [
            ModelCatalogV2.Provider(
                id: "anthropic",
                displayName: "Anthropic",
                defaultModelId: ModelCatalog.defaultModel(for: "anthropic"),
                models: ModelCatalog.list(for: "anthropic").map { e in
                    ModelCatalogV2.Provider.Model(
                        id: e.id,
                        displayName: e.displayName,
                        contextWindow: 200000,
                        inputPricePerMtokUsd: 1.0,
                        outputPricePerMtokUsd: 5.0,
                        deprecated: false,
                        deprecationReplacementId: nil
                    )
                }
            ),
            ModelCatalogV2.Provider(
                id: "openai",
                displayName: "OpenAI",
                defaultModelId: ModelCatalog.defaultModel(for: "openai"),
                models: ModelCatalog.list(for: "openai").map { e in
                    ModelCatalogV2.Provider.Model(
                        id: e.id,
                        displayName: e.displayName,
                        contextWindow: 128000,
                        inputPricePerMtokUsd: 0.15,
                        outputPricePerMtokUsd: 0.6,
                        deprecated: false,
                        deprecationReplacementId: nil
                    )
                }
            ),
            ModelCatalogV2.Provider(
                id: "gemini",
                displayName: "Gemini",
                defaultModelId: ModelCatalog.defaultModel(for: "gemini"),
                models: ModelCatalog.list(for: "gemini").map { e in
                    ModelCatalogV2.Provider.Model(
                        id: e.id,
                        displayName: e.displayName,
                        contextWindow: 1000000,
                        inputPricePerMtokUsd: 0.075,
                        outputPricePerMtokUsd: 0.3,
                        deprecated: false,
                        deprecationReplacementId: nil
                    )
                }
            )
        ]
        let payload = ModelCatalogV2(
            version: Self.modelsVersion,
            generatedAt: Date(timeIntervalSince1970: 0),
            providers: providers
        )
        try writeJSON(payload, name: "models-v\(Self.modelsVersion).json", into: dir)
    }

    // MARK: - Helpers

    func writeJSON<T: Encodable>(_ value: T, name: String, into dir: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(value)
        let url = dir.appendingPathComponent(name)
        try data.write(to: url, options: .atomic)
    }

    static func kindString(_ kind: RegisterRule.Kind) -> String {
        switch kind {
        case .use:    return "use"
        case .avoid:  return "avoid"
        case .prefer: return "prefer"
        case .note:   return "note"
        }
    }

    static func sha256Base64(_ s: String) -> String {
        let data = Data(s.utf8)
        let hash = SHA256.hash(data: data)
        return Data(hash).base64EncodedString()
    }
}
