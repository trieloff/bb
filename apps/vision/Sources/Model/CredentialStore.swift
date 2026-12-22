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
        let values: [String: Any] = [
            kSecValueData as String: Data(credential.utf8),
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        var status = SecItemUpdate(item(profileID) as CFDictionary, values as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(
                item(profileID).merging(values) { $1 } as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw KeychainError(status: status) }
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
