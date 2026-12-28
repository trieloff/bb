import Foundation
import Testing
import WebKit

@testable import BBVision

/// Answers bb connect's requests in place of the network.
private final class ConnectStub: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var sessions = 0
    nonisolated(unsafe) static var isRevoked = false
    /// How many answers of the plugin get lost on the way.
    nonisolated(unsafe) static var losses = 0
    /// Whether bb connect can't be reached.
    nonisolated(unsafe) static var isAway = false

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let url = request.url!
        if Self.losses > 0, url.path().contains("/rpc/") {
            Self.losses -= 1
            client?.urlProtocol(self, didFailWithError: URLError(.networkConnectionLost))
            return
        }
        if Self.isAway, url.path() == "/api/connect/desktop-session" {
            client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
            return
        }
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
            case "/api/v1/plugins/decisions/rpc/listQueue"
            where request.value(forHTTPHeaderField: "cookie") == "bbs=v\(Self.sessions)":
                (200, #"{"ok":true,"result":{"entries":[],"held":[],"coordinators":{"total":3,"working":1}}}"#)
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
@Suite(.serialized)
struct SessionTests {
    /// It said so until somebody asked for something, and a page that was to load never did.
    @Test func signsInOnceTheNetworkIsBack() async throws {
        ConnectStub.isRevoked = false
        ConnectStub.isAway = true
        defer { ConnectStub.isAway = false }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [ConnectStub.self]
        let suite = "SessionTests-\(UUID().uuidString)"
        let credentials = CredentialStore(service: suite)
        let profile = ServerProfile(
            id: "away", label: "Away", serverURL: URL(string: "https://stub.example.test")!, mode: .connect)
        try credentials.write("device-secret", for: profile.id)
        defer { credentials.remove(profile.id) }
        let session = ServerSession(
            profile: profile, credentials: credentials,
            client: ConnectClient(session: URLSession(configuration: configuration)))
        defer { session.stop() }
        session.patience = 0.1

        await session.prepare()
        guard case .failed = session.state else {
            Issue.record("\(session.state)")
            return
        }
        ConnectStub.isAway = false
        for _ in 0..<100 where session.state != .ready { try await Task.sleep(for: .milliseconds(50)) }
        #expect(session.state == .ready, "Nobody asks, and it doesn't try by itself")
    }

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

        // The way the widgets take, without a page.
        let link = ServerLink(
            profile: profile, credential: credentials.read(profile.id), client: model.client)
        #expect(try await link.attention().coordinators.total == 3)
        let signedIn = ConnectStub.sessions
        _ = try await link.attention()
        #expect(ConnectStub.sessions == signedIn, "It signs in once")
        ConnectStub.losses = 1
        #expect(try await link.attention().coordinators.total == 3, "It doesn't try again")
        ConnectStub.losses = 2
        await #expect(throws: URLError.self) { try await link.attention() }

        ConnectStub.isRevoked = true
        await session.prepare(force: true)
        #expect(session.state == .needsPairing)
        await #expect(throws: ServerLink.Failure.needsApp) {
            try await ServerLink(profile: profile, credential: "old", client: model.client)
                .attention()
        }

        model.remove(profile)
        #expect(credentials.read(profile.id) == nil)
        #expect(model.profiles.isEmpty)
    }
}
