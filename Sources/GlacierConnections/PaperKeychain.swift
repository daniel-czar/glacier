import Foundation
import Security

public protocol PaperKeyStoring: Sendable {
    func hasKey() -> Bool
    func read() -> String?
    func save(_ key: String) throws
    func remove() throws
}

/// Paper uses one Glacier-owned Keychain item with no discovery or fallback.
public struct PaperKeychain: PaperKeyStoring {
    public static let service = "local.Glacier.Development.OpenAlex"
    public static let account = "api-key"

    public init() {}

    private var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: Self.service,
         kSecAttrAccount as String: Self.account]
    }

    public func hasKey() -> Bool {
        SecItemCopyMatching(query as CFDictionary, nil) == errSecSuccess
    }

    public func read() -> String? {
        var request = query
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(request as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    public func save(_ key: String) throws {
        let value = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { throw ConnectionError.missingCredential }
        guard value.utf8.count <= 4_096, value.utf8.allSatisfy({ (33...126).contains($0) }) else {
            throw ConnectionError.invalidCredentialSource
        }
        let data = Data(value.utf8)
        let update = [kSecValueData as String: data]
        var status = SecItemUpdate(query as CFDictionary, update as CFDictionary)
        if status == errSecItemNotFound {
            var item = query
            item[kSecValueData as String] = data
            item[kSecAttrLabel as String] = "Glacier Paper · OpenAlex key"
            item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            status = SecItemAdd(item as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw ConnectionError.credentialUnavailable }
    }

    public func remove() throws {
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw ConnectionError.credentialUnavailable
        }
    }
}
