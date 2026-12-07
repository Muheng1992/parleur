import Foundation

// CONTEXT: BYOK —— 每個使用者用自己的 API key。查找順序（高 → 低）：
//   1. 環境變數（ANTHROPIC_API_KEY / OPENAI_API_KEY / GEMINI_API_KEY），
//      從 Xcode scheme 跑時方便覆寫。
//   2. macOS Keychain —— 使用者在「API」分頁輸入的 key（一般使用者走這條）。
//   3. App bundle 內的 LLMKeys.plist —— 僅供開發者自用 build：
//      `scripts/sync-llm-keys.sh` 從本機 env 檔產生，已 gitignore。
//
// AI-INVARIANT: LLMKeys.plist 絕對不能進 git，也不能出現在公開發佈的 build。
struct LLMKeys: Sendable {
    typealias KeychainReader = @Sendable (LLMEngine) -> String?

    private let environment: [String: String]
    private let bundled: [String: String]
    private let keychain: KeychainReader

    static let plistName = "LLMKeys"

    init(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        bundle: Bundle = .main,
        keychain: @escaping KeychainReader = { KeychainStore.shared.apiKey(for: $0) }
    ) {
        self.environment = environment
        self.bundled = Self.loadPlist(bundle: bundle)
        self.keychain = keychain
    }

    /// 回傳該引擎可用的 key；CLI 引擎永遠回 nil。
    func key(for engine: LLMEngine) -> String? {
        guard let name = engine.keyName else { return nil }
        for candidate in [environment[name], keychain(engine), bundled[name]] {
            let trimmed = candidate?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if !trimmed.isEmpty { return trimmed }
        }
        return nil
    }

    private static func loadPlist(bundle: Bundle) -> [String: String] {
        guard let url = bundle.url(forResource: plistName, withExtension: "plist"),
              let data = try? Data(contentsOf: url),
              let dict = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: String] else {
            return [:]
        }
        return dict
    }
}
