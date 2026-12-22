import Foundation
import Testing
import WebKit

@testable import BBVision

/// Answers bb connect's requests in place of the network.
private final class ConnectStub: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var sessions = 0
    nonisolated(unsafe) static var isRevoked = false

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let url = request.url!
        let isPaired =
            request.value(forHTTPHeaderField: "x-bb-connect-machine") == "device-secret"
            && !Self.isRevoked
        let (status, body): (Int, String) =
            switch url.path() {
            case "/api/connect/redeem-machine":
                (200, #"{"credential":"device-secret","machineId":"m","serverUrl":"https://stub.example.test"}"#)
            case "/api/connect/desktop-session" where isPaired:
                {
                    Self.sessions += 1
                    let expiry = Date.now.timeIntervalSince1970 * 1000 + 3_600_000
                    return (
                        200,
                        #"{"cookie":{"domain":"stub.example.test","expiresAt":\#(Int(expiry)),"name":"bbs","value":"v\#(Self.sessions)"}}"#
                    )
                }()
            case "/api/connect/servers" where isPaired:
                (200, #"{"servers":[{"handle":"stub","name":"Stub","live":true},{"handle":"other","name":"Other","live":false}]}"#)
            default: (401, "{}")
            }
        client?.urlProtocol(
            self,
            didReceive: HTTPURLResponse(
                url: url, statusCode: status, httpVersion: nil, headerFields: nil)!,
            cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}

@MainActor
struct SessionTests {
    /// Pairs, signs pages and the native list in, and notices a revoked device.
    @Test func pairsAndSignsIn() async throws {
        ConnectStub.sessions = 0
        ConnectStub.isRevoked = false
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [ConnectStub.self]
        let suite = "SessionTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let credentials = CredentialStore(service: suite)
        let model = AppModel(
            defaults: defaults, credentials: credentials,
            client: ConnectClient(session: URLSession(configuration: configuration)))
        defer { defaults.removePersistentDomain(forName: suite) }

        let pairing = ConnectPairing(code: "ABCD-1234", base: URL(string: "https://example.test")!)
        try await model.pair(pairing, label: "")
        let profile = try #require(model.activeProfile)
        #expect(profile.label == "stub")
        #expect(credentials.read(profile.id) == "device-secret")
        // The credential belongs in the keychain alone.
        let saved = String(decoding: defaults.data(forKey: "servers") ?? Data(), as: UTF8.self)
        #expect(saved.contains("stub.example.test") && !saved.contains("device-secret"))

        let session = model.session(for: profile)
        await session.prepare()
        #expect(session.state == .ready)
        #expect(await session.cookieHeader()?.contains("bbs=v") == true)
        let minted = ConnectStub.sessions
        await session.prepare()
        #expect(ConnectStub.sessions == minted, "A session still valid was minted again")

        #expect(try await model.accountServers().map(\.handle) == ["other"])

        ConnectStub.isRevoked = true
        await session.prepare(force: true)
        #expect(session.state == .needsPairing)

        model.remove(profile)
        #expect(credentials.read(profile.id) == nil)
        #expect(model.profiles.isEmpty)
    }
}
