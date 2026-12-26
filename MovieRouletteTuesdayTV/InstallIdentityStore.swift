import Foundation
import Security
import MRTCore

/// Per-install community identity for Apple TV.
///
/// A random 32-byte secret is generated once, stored as 64-character lowercase
/// hex in the Keychain, and never synced or backed up:
/// `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly` and
/// `kSecAttrSynchronizable = false`. The server only ever sees
/// `sha256(secret)` at registration; writes send `Authorization: Bearer <secret>`.
struct InstallIdentityStore: Sendable {
    static let shared = InstallIdentityStore()

    static let defaultService = "com.movieroulettetuesday.app.tv.community"
    static let defaultAccount = "install-secret"
    static let secretByteCount = 32
    static let secretHexLength = 64

    var service: String
    var account: String

    init(service: String = defaultService, account: String = defaultAccount) {
        self.service = service
        self.account = account
    }

    /// Query attributes used for every Keychain read and write.
    var baseQuery: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrSynchronizable as String: kCFBooleanFalse as Any,
        ]
    }

    /// Attributes written with a new secret. Exposed so tests can assert
    /// ThisDeviceOnly + non-syncing without reading the secret back.
    static var addAttributes: [String: Any] {
        [
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
            kSecAttrSynchronizable as String: kCFBooleanFalse as Any,
        ]
    }

    func loadSecret() throws -> String? {
        var query = baseQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = item as? Data,
              let secret = String(data: data, encoding: .utf8),
              Self.isValidSecret(secret) else {
            if status == errSecSuccess { throw CommunityError.service("Couldn’t read this Apple TV’s community identity.") }
            throw CommunityError.service("Keychain error \(status).")
        }
        return secret
    }

    /// Returns the existing secret, or creates and stores a new one.
    @discardableResult
    func loadOrCreateSecret() throws -> String {
        if let existing = try loadSecret() { return existing }
        let secret = try Self.generateSecret()
        try saveSecret(secret)
        return secret
    }

    func saveSecret(_ secret: String) throws {
        guard Self.isValidSecret(secret) else {
            throw CommunityError.service("Install secret must be 64 lowercase hex characters.")
        }
        try deleteSecret()
        var add = baseQuery
        add[kSecValueData as String] = Data(secret.utf8)
        for (key, value) in Self.addAttributes { add[key] = value }
        let status = SecItemAdd(add as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw CommunityError.service("Couldn’t save this Apple TV’s community identity (\(status)).")
        }
    }

    func deleteSecret() throws {
        let status = SecItemDelete(baseQuery as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw CommunityError.service("Couldn’t clear this Apple TV’s community identity (\(status)).")
        }
    }

    /// Reads back Keychain attributes for the stored secret (no secret bytes).
    func storedAttributes() throws -> [String: Any]? {
        var query = baseQuery
        query[kSecReturnAttributes as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let attrs = item as? [String: Any] else {
            throw CommunityError.service("Keychain error \(status).")
        }
        return attrs
    }

    static func generateSecret() throws -> String {
        var bytes = [UInt8](repeating: 0, count: secretByteCount)
        let status = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        guard status == errSecSuccess else {
            throw CommunityError.service("Couldn’t generate a community identity.")
        }
        return bytes.map { String(format: "%02x", $0) }.joined()
    }

    static func isValidSecret(_ secret: String) -> Bool {
        secret.count == secretHexLength && secret.unicodeScalars.allSatisfy { scalar in
            (scalar >= "0" && scalar <= "9") || (scalar >= "a" && scalar <= "f")
        }
    }

    /// Lowercase hex SHA-256 of the bearer secret string (UTF-8), matching the Worker.
    static func installHash(for secret: String) -> String {
        SHA256Digest.hex(secret)
    }
}
