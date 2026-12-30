import CryptoKit
import Foundation

/// The one key for links that act without asking. It's only on this device, and only the app has it.
struct LinkKey {
    var store = CredentialStore(service: "bb-link-key", isShared: false)
    private static let name = "links"

    var isThere: Bool { store.read(Self.name) != nil }
    var current: String? { store.read(Self.name) }

    /// Makes one. The one before stops working.
    func renew() throws {
        let bytes = SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }
        let key = bytes.base64EncodedString().replacing("+", with: "-").replacing("/", with: "_").replacing("=", with: "")
        try store.write(key, for: Self.name)
    }

    func remove() { store.remove(Self.name) }

    /// Takes as long whichever part of it is wrong.
    func fits(_ given: String?) -> Bool {
        guard let given, let current else { return false }
        return SHA256.hash(data: Data(given.utf8)) == SHA256.hash(data: Data(current.utf8))
    }
}
