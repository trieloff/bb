import CryptoKit
import Foundation

/// What the iPhone hands its watch: which server it's at, and the way in. The
/// watch then asks the server itself, also without the iPhone near.
///
/// The iPhone leaves only the mark where the system keeps it for the watch. The
/// credential goes in the answer when the watch asks, which nobody stores, and from
/// there into the watch's own keychain.
struct Handover: Codable, Equatable, Sendable {
    /// Nil if the iPhone has none, so the watch has none either.
    var server: ServerProfile?
    var credential: String?

    /// The keys of what goes back and forth.
    static let markKey = "mark"
    static let askKey = "ask"
    static let answerKey = "handover"

    /// What this device has now.
    static func current(_ credentials: CredentialStore = CredentialStore()) -> Handover {
        guard let server = AppGroup.server else { return Handover() }
        return Handover(server: server, credential: credentials.read(server.id))
    }

    /// Another one for another server or credential, which doesn't tell either.
    var mark: String {
        guard let server else { return "none" }
        let parts = [
            server.id, server.label, server.serverURL.absoluteString, server.mode.rawValue,
            credential ?? "",
        ]
        return SHA256.hash(data: Data(parts.joined(separator: "\n").utf8))
            .prefix(12).map { String(format: "%02x", $0) }.joined()
    }

    /// Makes this the device's own, in the place of what it had.
    func keep(_ credentials: CredentialStore = CredentialStore()) throws {
        if let old = AppGroup.server, old.id != server?.id { credentials.remove(old.id) }
        if let server {
            if let credential {
                try credentials.write(credential, for: server.id)
            } else {
                credentials.remove(server.id)
            }
        }
        AppGroup.server = server
    }
}
