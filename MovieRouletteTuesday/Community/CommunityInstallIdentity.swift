import Foundation
import MRTCore
import Security

/// Persistence for the per-install community secret. Production uses Keychain;
/// tests inject an in-memory store.
protocol InstallSecretStoring: Sendable {
    func loadSecret() throws -> String?
    func saveSecret(_ secret: String) throws
    func deleteSecret() throws
}

/// Random 32-byte install secret (64-char lowercase hex), matching
/// `backend/src/crypto.ts` (`sha256Hex(secret)` over the UTF-8 bearer string)
/// and `backend/src/validation.ts` (32...128 ASCII, no whitespace).
enum CommunityInstallSecret {
    static let byteCount = 32
    static let hexLength = 64

    static func generate() throws -> String {
        var bytes = [UInt8](repeating: 0, count: byteCount)
        let status = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        guard status == errSecSuccess else {
            throw CommunityError.service("Couldn’t reach the show’s server. Try again later.")
        }
        return bytes.map { String(format: "%02x", $0) }.joined()
    }

    /// Lowercase hex SHA-256 of the bearer secret string, as `POST /v1/register` expects.
    static func installHash(for secret: String) -> String {
        SHA256Digest.hex(secret)
    }

    static func isValidBearerSecret(_ secret: String) -> Bool {
        secret.count >= 32 && secret.count <= 128
            && secret.unicodeScalars.allSatisfy { $0.isASCII && $0.value >= 0x21 && $0.value <= 0x7E }
    }
}

/// This-device-only, non-syncing Keychain item for the install secret.
/// `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly` keeps it out of backups
/// restored onto another device; `kSecAttrSynchronizable = false` keeps it out
/// of iCloud Keychain.
final class KeychainInstallSecretStore: InstallSecretStoring, @unchecked Sendable {
    static let defaultService = "com.movieroulettetuesday.app.community"
    static let defaultAccount = "install-secret"

    let service: String
    let account: String

    init(service: String = defaultService, account: String = defaultAccount) {
        self.service = service
        self.account = account
    }

    func loadSecret() throws -> String? {
        var query = baseQuery()
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = item as? Data, let secret = String(data: data, encoding: .utf8) else {
            throw CommunityError.service("Couldn’t reach the show’s server. Try again later.")
        }
        return secret
    }

    func saveSecret(_ secret: String) throws {
        try deleteSecret()
        var query = baseQuery()
        query[kSecValueData as String] = Data(secret.utf8)
        query[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let status = SecItemAdd(query as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw CommunityError.service("Couldn’t reach the show’s server. Try again later.")
        }
    }

    func deleteSecret() throws {
        let status = SecItemDelete(baseQuery() as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw CommunityError.service("Couldn’t reach the show’s server. Try again later.")
        }
    }

    /// Attributes of the stored item, for tests. Nil when nothing is stored.
    func storedAttributes() throws -> [String: Any]? {
        var query = baseQuery()
        query[kSecReturnAttributes as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let attrs = item as? [String: Any] else {
            throw CommunityError.service("Couldn’t reach the show’s server. Try again later.")
        }
        return attrs
    }

    private func baseQuery() -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrSynchronizable as String: kCFBooleanFalse as Any,
        ]
    }
}

/// In-memory secret store for unit tests (never touches the Keychain).
final class MemoryInstallSecretStore: InstallSecretStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var secret: String?

    init(secret: String? = nil) {
        self.secret = secret
    }

    func loadSecret() throws -> String? {
        lock.lock(); defer { lock.unlock() }
        return secret
    }

    func saveSecret(_ secret: String) throws {
        lock.lock(); defer { lock.unlock() }
        self.secret = secret
    }

    func deleteSecret() throws {
        lock.lock(); defer { lock.unlock() }
        secret = nil
    }
}
