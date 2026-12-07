import Foundation
import Security

/// BYOK：使用者自己的 API key 存在 macOS Keychain（generic password），
/// 存在登入鑰匙圈（login keychain），不會同步到 iCloud。
final class KeychainStore: @unchecked Sendable {
    static let shared = KeychainStore()

    private let service: String

    init(service: String = (Bundle.main.bundleIdentifier ?? "parleur") + ".api-keys") {
        self.service = service
    }

    func apiKey(for engine: LLMEngine) -> String? {
        guard engine.needsAPIKey else { return nil }
        return read(account: engine.rawValue)
    }

    /// 空字串代表刪除。回傳是否成功（UI 依此顯示錯誤）。
    @discardableResult
    func setAPIKey(_ value: String, for engine: LLMEngine) -> Bool {
        guard engine.needsAPIKey else { return false }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return delete(account: engine.rawValue)
        } else {
            return write(account: engine.rawValue, value: trimmed)
        }
    }

    // MARK: - Keychain primitives

    private func baseQuery(account: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
    }

    private func read(account: String) -> String? {
        var query = baseQuery(account: account)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data,
              let s = String(data: data, encoding: .utf8), !s.isEmpty else {
            return nil
        }
        return s
    }

    private func write(account: String, value: String) -> Bool {
        let data = Data(value.utf8)
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]
        let query = baseQuery(account: account)
        let status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            var add = query
            add.merge(attributes) { $1 }
            return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
        }
        return status == errSecSuccess
    }

    private func delete(account: String) -> Bool {
        let status = SecItemDelete(baseQuery(account: account) as CFDictionary)
        return status == errSecSuccess || status == errSecItemNotFound
    }
}
