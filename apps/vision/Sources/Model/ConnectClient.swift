import Foundation

/// bb connect's device API, as packages/connect-client speaks it.
struct ConnectClient: Sendable {
    enum Failure: Error, Equatable, LocalizedError {
        case invalidCode, expired, alreadyUsed, deviceLimit
        case unauthorized
        case unreachable(String)
        case unexpectedAnswer

        var errorDescription: String? {
            switch self {
            case .invalidCode:
                "Code not recognized. Codes come from bb Settings → Mobile, or `bb connect machine-code`."
            case .expired:
                "That code expired. Codes last ten minutes; make a new one and try again."
            case .alreadyUsed:
                "That code was already used. Each code works once; make a new one and try again."
            case .deviceLimit:
                "This account already has the maximum number of paired devices. Remove one in the getbb.app dashboard, then pair again."
            case .unauthorized:
                "bb connect no longer accepts this device. Pair it again with a new code."
            case .unreachable(let detail):
                "Could not reach bb connect: \(detail)"
            case .unexpectedAnswer:
                "bb connect answered in a way this app doesn't understand."
            }
        }
    }

    struct Redeemed: Sendable, Equatable {
        let credential: String
        let serverURL: URL
        let handle: String
    }

    struct SessionCookie: Sendable, Equatable {
        let name: String
        let value: String
        let domain: String
        let expiresAt: Date
    }

    struct AccountServer: Sendable, Equatable, Identifiable {
        let handle: String
        let name: String
        let isLive: Bool
        let url: URL
        var id: String { handle }
    }

    var session: URLSession = .shared

    func redeem(_ pairing: ConnectPairing, deviceName: String) async throws -> Redeemed {
        var request = URLRequest(url: pairing.base.appending(path: "api/connect/redeem-machine"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.httpBody = try JSONEncoder().encode([
            "code": pairing.code, "deviceName": deviceName, "kind": "mobile",
        ])
        let (data, status) = try await send(request)
        guard (200..<300).contains(status) else {
            throw Self.redeemFailure(status: status, body: data)
        }
        struct Answer: Decodable {
            let credential: String
            let serverUrl: String?
        }
        guard let answer = try? JSONDecoder().decode(Answer.self, from: data),
            let server = answer.serverUrl.flatMap(URL.init(string:)),
            let handle = Self.handle(of: server, base: pairing.base)
        else { throw Failure.unexpectedAnswer }
        return Redeemed(credential: answer.credential, serverURL: server, handle: handle)
    }

    static func redeemFailure(status: Int, body: Data) -> Failure {
        struct Wire: Decodable { let error: String }
        let code = (try? JSONDecoder().decode(Wire.self, from: body))?.error
        if code == "machine-limit" { return .deviceLimit }
        if code == "already-used" || status == 409 { return .alreadyUsed }
        if code == "expired" || status == 410 { return .expired }
        if status >= 500 { return .unreachable("HTTP \(status)") }
        return .invalidCode
    }

    /// The server's name on bb connect. A server outside the address the code
    /// was redeemed at must never receive the credential.
    static func handle(of server: URL, base: URL) -> String? {
        guard server.scheme == base.scheme, server.port == base.port,
            let host = server.host(), let dot = host.firstIndex(of: "."),
            String(host[host.index(after: dot)...]) == base.host()
        else { return nil }
        let handle = String(host[..<dot])
        return handle.isEmpty ? nil : handle
    }

    func desktopSession(server: URL, credential: String) async throws -> SessionCookie {
        var request = URLRequest(url: server.appending(path: "api/connect/desktop-session"))
        request.httpMethod = "POST"
        request.setValue(credential, forHTTPHeaderField: "x-bb-connect-machine")
        let data = try await authorized(request)
        struct Answer: Decodable {
            struct Cookie: Decodable {
                let domain: String
                let expiresAt: Double
                let name: String
                let value: String
            }
            let cookie: Cookie
        }
        guard let cookie = (try? JSONDecoder().decode(Answer.self, from: data))?.cookie,
            let host = server.host(), Self.cookieDomain(cookie.domain, covers: host)
        else { throw Failure.unexpectedAnswer }
        return SessionCookie(
            name: cookie.name, value: cookie.value, domain: cookie.domain,
            expiresAt: Date(timeIntervalSince1970: cookie.expiresAt / 1000))
    }

    static func cookieDomain(_ domain: String, covers host: String) -> Bool {
        let bare = domain.lowercased().trimmingPrefix(".")
        return !bare.isEmpty && (host == bare || host.hasSuffix(".\(bare)"))
    }

    func accountServers(server: URL, credential: String) async throws -> [AccountServer] {
        var request = URLRequest(url: server.appending(path: "api/connect/servers"))
        request.setValue(credential, forHTTPHeaderField: "x-bb-connect-machine")
        let data = try await authorized(request)
        struct Answer: Decodable {
            struct Server: Decodable {
                let handle: String
                let name: String
                let live: Bool
            }
            let servers: [Server]
        }
        guard let answer = try? JSONDecoder().decode(Answer.self, from: data),
            let base = ConnectPairing.connectBase(of: server)
        else { throw Failure.unexpectedAnswer }
        return answer.servers.compactMap { entry in
            ConnectPairing.serverURL(base: base, handle: entry.handle).map {
                AccountServer(handle: entry.handle, name: entry.name, isLive: entry.live, url: $0)
            }
        }
    }

    private func authorized(_ request: URLRequest) async throws -> Data {
        let (data, status) = try await send(request)
        if status == 401 || status == 403 { throw Failure.unauthorized }
        guard (200..<300).contains(status) else { throw Failure.unreachable("HTTP \(status)") }
        return data
    }

    private func send(_ request: URLRequest) async throws -> (Data, Int) {
        var request = request
        request.httpShouldHandleCookies = false
        request.timeoutInterval = 15
        do {
            let (data, response) = try await session.data(for: request)
            return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
        } catch {
            throw Failure.unreachable(error.localizedDescription)
        }
    }
}
