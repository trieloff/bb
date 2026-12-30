import Foundation
import Security

/// Keeps each paired server's device credential in the keychain, on this
/// device only.
struct CredentialStore: Sendable {
    struct KeychainError: Error, LocalizedError {
        let status: OSStatus
        var errorDescription: String? {
            "Could not use the keychain (\(SecCopyErrorMessageString(status, nil) as String? ?? String(status)))."
        }
    }

    var service = "bb-connect-credential"
    /// Whether the widgets and the share sheet have them, too.
    var isShared = true

    func read(_ profileID: String) -> String? {
        var query = item(profileID)
        query[kSecReturnData as String] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
            let data = result as? Data
        else { return nil }
        return String(data: data, encoding: .utf8)
    }

    func write(_ credential: String, for profileID: String) throws {
        var values = item(profileID)
        values[kSecValueData as String] = Data(credential.utf8)
        values[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        // Where the widgets and the share sheet find it as well. Everything else looks in all groups.
        values[kSecAttrAccessGroup as String] = isShared ? AppGroup.keychain : AppGroup.ownKeychain
        remove(profileID)
        var status = SecItemAdd(values as CFDictionary, nil)
        if status == errSecMissingEntitlement {
            values[kSecAttrAccessGroup as String] = nil
            status = SecItemAdd(values as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw KeychainError(status: status) }
    }

    /// Moves one that an older version of the app kept to itself to where
    /// the widgets and the share sheet find it.
    func share(_ profileID: String) {
        guard let group = AppGroup.keychain, let credential = read(profileID) else { return }
        var query = item(profileID)
        query[kSecAttrAccessGroup as String] = group
        guard SecItemCopyMatching(query as CFDictionary, nil) == errSecItemNotFound else { return }
        try? write(credential, for: profileID)
    }

    func remove(_ profileID: String) {
        SecItemDelete(item(profileID) as CFDictionary)
    }

    private func item(_ profileID: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: profileID,
        ]
    }
}
