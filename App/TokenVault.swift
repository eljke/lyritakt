import Foundation
import Security

enum TokenVault {
    enum Failure: Error {
        case invalidToken
        case keychain(OSStatus)
    }

    private static let key: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "net.eljke.yandexlyrics.ynison",
        kSecAttrAccount as String: "oauth"
    ]

    static func read() throws -> String? {
        var query = key
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw Failure.keychain(status) }
        guard let data = item as? Data, let token = String(data: data, encoding: .utf8) else {
            throw Failure.invalidToken
        }
        return token
    }

    static func save(_ input: String) throws -> String {
        let token = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789._~-")
        guard (8...4096).contains(token.utf8.count), token.unicodeScalars.allSatisfy(allowed.contains) else {
            throw Failure.invalidToken
        }
        let attributes: [String: Any] = [
            kSecValueData as String: Data(token.utf8),
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        ]
        let updated = SecItemUpdate(key as CFDictionary, attributes as CFDictionary)
        if updated == errSecItemNotFound {
            let item = key.merging(attributes) { _, value in value }
            let added = SecItemAdd(item as CFDictionary, nil)
            guard added == errSecSuccess else { throw Failure.keychain(added) }
        } else if updated != errSecSuccess {
            throw Failure.keychain(updated)
        }
        return token
    }

    static func remove() throws {
        let status = SecItemDelete(key as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw Failure.keychain(status) }
    }
}
