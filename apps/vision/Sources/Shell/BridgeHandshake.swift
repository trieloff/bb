import Foundation

/// Who the shell says it is, checked by nativeShellHandshakeSchema in
/// packages/mobile-bridge/src/handshake.ts, which rejects unknown fields.
struct BridgeHandshake: Encodable, Sendable {
    /// MOBILE_BRIDGE_VERSION in packages/mobile-bridge/src/version.ts.
    static let bridgeVersion = 6

    struct Insets: Encodable, Sendable {
        var top = 0.0
        var right = 0.0
        var bottom = 0.0
        var left = 0.0
    }

    struct Server: Encodable, Sendable {
        let id: String
        let name: String
        let origin: String
        let kind: String
        let active: Bool
    }

    var bridgeVersion = Self.bridgeVersion
    let appVersion: String
    /// The protocol knows ios and android; visionOS answers as the closer one.
    var platform = "ios"
    let profileMode: String
    let secureContext: Bool
    var safeArea = Insets()
    let capabilities: [String]
    var nativeDownloads = true
    let servers: [Server]

    init(profile: ServerProfile, profiles: [ServerProfile], appVersion: String) {
        self.appVersion = appVersion
        profileMode = profile.mode.rawValue
        let isSecure = profile.serverURL.scheme == "https"
        secureContext = isSecure
        // No haptics on Apple Vision Pro, so the page isn't told there are any.
        capabilities =
            ["share", "open-external", "safe-area", "open-native"]
            + (isSecure ? ["voice-recording"] : [])
        servers = Self.servers(profiles, active: profile.id)
    }

    static func servers(_ profiles: [ServerProfile], active: String?) -> [Server] {
        profiles.compactMap { profile in
            ServerAddress.origin(profile.serverURL).map {
                Server(
                    id: profile.id, name: profile.label, origin: $0,
                    kind: profile.mode == .connect ? "account" : "custom",
                    active: profile.id == active)
            }
        }
    }

    func script(bridge: String) throws -> String {
        let json = String(decoding: try JSONEncoder().encode(self), as: UTF8.self)
        return "(function () {\n\(bridge)\ninstallBridge(\(json));\n})();"
    }
}
