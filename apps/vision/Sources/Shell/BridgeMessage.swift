import Foundation

/// What a page asks of the shell, as packages/mobile-bridge/src/messages.ts
/// defines it. Messages this app has no use for parse to nil.
enum BridgeMessage: Equatable, Sendable {
    enum VoiceAction: String, Sendable { case start, stop, discard }

    enum Request: Equatable, Sendable {
        case voice(VoiceAction)
        case openApplication(URL)
        case share(title: String?, text: String?, url: URL?)
        case renewSession
        /// A request this shell doesn't serve, answered with an error so the
        /// page doesn't wait for it.
        case unsupported(String)
    }

    case ready(path: String)
    case title(String, path: String)
    case capabilities([String])
    case haptic(PageHaptic)
    case openExternal(URL)
    case openNative(String)
    case switchServer(String)
    case request(id: String, Request)

    init?(json: String) {
        guard
            let value = try? JSONSerialization.jsonObject(with: Data(json.utf8)),
            let message = value as? [String: Any], let type = message["type"] as? String
        else { return nil }
        switch type {
        case "ready":
            guard let path = Self.path(message["path"]) else { return nil }
            self = .ready(path: path)
        case "title":
            guard let path = Self.path(message["path"]) else { return nil }
            self = .title(message["title"] as? String ?? "", path: path)
        case "capabilities":
            self = .capabilities(message["capabilities"] as? [String] ?? [])
        case "haptic":
            guard let haptic = (message["kind"] as? String).flatMap(PageHaptic.init)
            else { return nil }
            self = .haptic(haptic)
        case "open-external":
            guard let url = Self.webURL(message["url"]) else { return nil }
            self = .openExternal(url)
        case "open-native":
            guard let screen = message["screen"] as? String else { return nil }
            self = .openNative(screen)
        case "switch-server":
            guard let id = message["id"] as? String else { return nil }
            self = .switchServer(id)
        case "request":
            guard let id = message["id"] as? String, !id.isEmpty, id.count <= 64,
                let request = message["request"] as? [String: Any],
                let kind = request["kind"] as? String
            else { return nil }
            self = .request(
                id: id,
                Self.request(kind: kind, payload: request["payload"] as? [String: Any] ?? [:]))
        default:
            return nil
        }
    }

    private static func request(kind: String, payload: [String: Any]) -> Request {
        switch kind {
        case "voice-recording":
            if let action = (payload["action"] as? String).flatMap(VoiceAction.init) {
                return .voice(action)
            }
        case "open-application":
            if let url = applicationURL(payload["url"]) { return .openApplication(url) }
        case "share":
            let text = payload["text"] as? String
            let url = webURL(payload["url"])
            if text != nil || url != nil {
                return .share(title: payload["title"] as? String, text: text, url: url)
            }
        case "renew-session":
            return .renewSession
        default:
            break
        }
        return .unsupported(kind)
    }

    private static func path(_ value: Any?) -> String? {
        (value as? String).flatMap { ServerAddress.isAppPath($0) ? $0 : nil }
    }

    static func webURL(_ value: Any?) -> URL? {
        guard let url = (value as? String).flatMap(URL.init(string:)),
            ["http", "https"].contains(url.scheme?.lowercased())
        else { return nil }
        return url
    }

    /// Schemes a page may not hand to another app; packages/domain's
    /// application-url.ts blocks the same ones.
    private static let blockedSchemes: Set<String> = [
        "http", "https", "mailto", "file", "javascript", "vbscript", "data", "blob", "about",
        "filesystem", "shell", "smb", "bb", "bbvision",
    ]

    private static func applicationURL(_ value: Any?) -> URL? {
        guard let text = value as? String, text.count <= 8192,
            text.rangeOfCharacter(from: .whitespacesAndNewlines.union(.controlCharacters)) == nil,
            let url = URL(string: text), let scheme = url.scheme?.lowercased(),
            !blockedSchemes.contains(scheme), url.user() == nil, url.password() == nil
        else { return nil }
        return url
    }
}
