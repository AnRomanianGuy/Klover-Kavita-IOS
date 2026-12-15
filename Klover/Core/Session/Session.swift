import Foundation
import Security

// A login on one Kavita server. Tokens live in the Keychain, the rest is not secret.
nonisolated struct Session: Codable, Sendable, Equatable {
    var serverUrl: String
    var token: String
    var refreshToken: String?
    var apiKey: String
    var username: String
    var userId: Int
}

// Keychain wrapper for the session secrets: encrypted at rest by the system and not part of unencrypted backups.
nonisolated enum Keychain {
    private static let service = "com.AnRomanianGuy.Klover"

    static func read(_ account: String) -> Data? {
        var query = base(account)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &out) == errSecSuccess else { return nil }
        return out as? Data
    }

    @discardableResult
    static func write(_ account: String, _ data: Data) -> Bool {
        let query = base(account)
        let update: [String: Any] = [kSecValueData as String: data]
        let status = SecItemUpdate(query as CFDictionary, update as CFDictionary)
        if status == errSecSuccess { return true }
        var add = query
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
    }

    static func delete(_ account: String) {
        SecItemDelete(base(account) as CFDictionary)
    }

    private static func base(_ account: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }
}

nonisolated enum SessionVault {
    private static let account = "session"

    static func load() -> Session? {
        guard let data = Keychain.read(account) else { return nil }
        return try? JSONDecoder().decode(Session.self, from: data)
    }

    static func save(_ session: Session) {
        guard let data = try? JSONEncoder().encode(session) else { return }
        Keychain.write(account, data)
    }

    static func clear() {
        Keychain.delete(account)
    }
}
