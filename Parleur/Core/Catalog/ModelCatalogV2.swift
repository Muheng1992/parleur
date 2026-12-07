import Foundation

// CONTEXT: Wave 2 — pure value type for the /catalog/models payload.
// Named "V2" to disambiguate from the existing `ModelCatalog` enum, which
// is now demoted to a fallback baseline (see `CatalogAccess`). Lives in
// the Domain layer (Foundation only).
//
// Wire schema mirrors `internal/catalog/models.go`. Pricing is per million
// tokens in USD; `deprecated`/`deprecation_replacement_id` lets the client
// surface a banner when a default model goes EOL without forcing a release.
struct ModelCatalogV2: Codable, Equatable, Sendable {
    let version: Int
    let generatedAt: Date
    let providers: [Provider]

    struct Provider: Codable, Equatable, Sendable {
        /// Provider id: "anthropic" | "openai" | "gemini" — matches the
        /// strings already used by `SettingsKeys.writeProvider`.
        let id: String
        let displayName: String
        /// The model id we recommend by default for this provider. Mac's
        /// existing `SettingsKeys.defaultAnthropicModel` etc. constants
        /// keep working as a hard fallback when no remote catalog is
        /// available.
        let defaultModelId: String
        let models: [Model]

        struct Model: Codable, Equatable, Sendable {
            let id: String
            let displayName: String
            let contextWindow: Int
            let inputPricePerMtokUsd: Double
            let outputPricePerMtokUsd: Double
            let deprecated: Bool
            let deprecationReplacementId: String?

            enum CodingKeys: String, CodingKey {
                case id
                case displayName = "display_name"
                case contextWindow = "context_window"
                case inputPricePerMtokUsd = "input_price_per_mtok_usd"
                case outputPricePerMtokUsd = "output_price_per_mtok_usd"
                case deprecated
                case deprecationReplacementId = "deprecation_replacement_id"
            }
        }

        enum CodingKeys: String, CodingKey {
            case id
            case displayName = "display_name"
            case defaultModelId = "default_model_id"
            case models
        }
    }

    enum CodingKeys: String, CodingKey {
        case version
        case generatedAt = "generated_at"
        case providers
    }

    static let empty = ModelCatalogV2(
        version: 0,
        generatedAt: Date(timeIntervalSince1970: 0),
        providers: []
    )

    func provider(id: String) -> Provider? {
        for p in providers where p.id == id { return p }
        return nil
    }

    func model(provider: String, id: String) -> Provider.Model? {
        guard let p = self.provider(id: provider) else { return nil }
        for m in p.models where m.id == id { return m }
        return nil
    }
}
