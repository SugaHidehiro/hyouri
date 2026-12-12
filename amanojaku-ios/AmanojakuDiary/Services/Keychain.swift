import Foundation
import Security

@MainActor
enum Keychain {
    private static let attributes: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "local.p2hacks.amanojaku",
        kSecAttrAccount as String: "Gemini",
    ]

    static func load() throws -> String {
        var query = attributes
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecItemNotFound { return "" }
        try check(status)
        guard let data = item as? Data, let value = String(data: data, encoding: .utf8) else {
            throw Failure()
        }
        return value
    }

    static func save(_ key: String) throws {
        if key.isEmpty {
            let status = SecItemDelete(attributes as CFDictionary)
            if status != errSecItemNotFound { try check(status) }
            return
        }

        let data = Data(key.utf8)
        let change = [kSecValueData as String: data]
        let status = SecItemUpdate(attributes as CFDictionary, change as CFDictionary)
        if status == errSecItemNotFound {
            var query = attributes
            query[kSecValueData as String] = data
            query[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            try check(SecItemAdd(query as CFDictionary, nil))
        } else {
            try check(status)
        }
    }

    private static func check(_ status: OSStatus) throws {
        guard status == errSecSuccess else { throw Failure() }
    }

    struct Failure: LocalizedError {
        var errorDescription: String? { "キーチェーンを読み書きできませんでした。" }
    }
}
