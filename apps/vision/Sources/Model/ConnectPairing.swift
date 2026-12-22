import Foundation

/// What a pairing code carries: the code, and where to redeem it. bb shows it
/// as a QR code, a link or plain text. An iPhone or iPad scans it; Apple Vision
/// Pro apps can't use the cameras for that, so people paste or type it there.
struct ConnectPairing: Equatable, Sendable {
    static let defaultBase = URL(string: "https://getbb.app")!

    var code: String
    var base: URL

    /// Reads the JSON payload in bb's QR code, a link with `code=`, or a bare code.
    static func parse(_ raw: String) -> ConnectPairing? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("{") {
            guard
                let object = try? JSONSerialization.jsonObject(with: Data(text.utf8)),
                let record = object as? [String: Any]
            else { return nil }
            return make(
                code: record["code"] as? String,
                server: record["serverUrl"] as? String,
                base: (record["apex"] ?? record["apexUrl"]) as? String)
        }
        if text.contains("://") {
            guard let items = URLComponents(string: text)?.queryItems else { return nil }
            func value(_ names: String...) -> String? {
                names.lazy.compactMap { name in items.first { $0.name == name }?.value }.first
            }
            return make(
                code: value("code"), server: value("serverUrl", "server"),
                base: value("apex", "apexUrl"))
        }
        return make(code: text, server: nil, base: nil)
    }

    private static func make(code: String?, server: String?, base: String?) -> ConnectPairing? {
        guard let code = code.map(normalize), isCode(code) else { return nil }
        if let base = base.flatMap(webOrigin) { return ConnectPairing(code: code, base: base) }
        if let server = server.flatMap(webOrigin), let derived = connectBase(of: server) {
            return ConnectPairing(code: code, base: derived)
        }
        return ConnectPairing(code: code, base: defaultBase)
    }

    private static func normalize(_ code: String) -> String {
        code.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    }

    private static func isCode(_ code: String) -> Bool {
        code.wholeMatch(of: /[A-Z0-9][A-Z0-9-]{3,63}/) != nil
    }

    private static func webOrigin(_ value: String) -> URL? {
        guard let url = URL(string: value), ["http", "https"].contains(url.scheme) else { return nil }
        return ServerAddress.origin(url).flatMap(URL.init(string:))
    }

    /// bb connect's own address, from one of its servers: `lars.getbb.app` is
    /// a server of `getbb.app`.
    static func connectBase(of server: URL) -> URL? {
        guard var parts = URLComponents(url: server, resolvingAgainstBaseURL: false),
            let host = parts.host, let dot = host.firstIndex(of: ".")
        else { return nil }
        parts.host = String(host[host.index(after: dot)...])
        parts.path = ""
        return parts.url
    }

    static func serverURL(base: URL, handle: String) -> URL? {
        guard handle.wholeMatch(of: /[A-Za-z0-9-]+/) != nil,
            var parts = URLComponents(url: base, resolvingAgainstBaseURL: false),
            let host = parts.host
        else { return nil }
        parts.host = "\(handle.lowercased()).\(host)"
        parts.path = ""
        return parts.url
    }
}
