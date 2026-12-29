import Foundation
import Testing

@testable import BBVision

/// A server that answers at times.
private final class QueueStub: URLProtocol, @unchecked Sendable {
    static let host = "queue.example.test"
    nonisolated(unsafe) static var answers: [String: String] = [:]
    nonisolated(unsafe) static var sent = 0

    override class func canInit(with request: URLRequest) -> Bool { request.url?.host() == host }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let url = request.url!
        let answer = Self.answers[url.lastPathComponent]
        if url.lastPathComponent == "send" { Self.sent += 1 }
        client?.urlProtocol(
            self,
            didReceive: HTTPURLResponse(
                url: url, statusCode: answer == nil ? 503 : 200, httpVersion: nil,
                headerFields: ["content-type": "application/json"])!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data((answer ?? "{}").utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}

@MainActor
@Suite(.serialized)
struct PendingReadsTests {
    private static let message = """
        [{"id":"qmsg_1","origin":null,"originPluginId":null,"initiator":"user","senderThreadId":null,
          "threadId":"thr_1","content":[{"type":"text","text":"Then check the links","mentions":[]}],
          "model":"large","reasoningLevel":"medium","permissionMode":"full","serviceTier":"default",
          "groupWithNext":false,"sendAt":null,"state":"waiting","waitingOn":{"kind":"thread-busy"},
          "failureReason":null,"payload":{"kind":"inline"},"systemNotice":null,"editable":true,
          "createdAt":1,"updatedAt":1}]
        """

    private let pending: Pending

    init() {
        URLProtocol.registerClass(QueueStub.self)
        let model = AppModel(
            defaults: UserDefaults(suiteName: "PendingReadsTests")!,
            credentials: CredentialStore(service: "PendingReadsTests"))
        pending = Pending(
            threadID: "thr_1",
            session: model.session(
                for: ServerProfile(
                    id: "p", label: "P", serverURL: URL(string: "http://\(QueueStub.host)")!,
                    mode: .direct)))
    }

    private func read(_ answers: [String: String], with engine: TimelineEngine) async {
        QueueStub.answers = answers
        await pending.show(
            await pending.fetch(), status: "active", displayStatus: "active", with: engine)
    }

    @Test func keepsTheQueueWhileTheServerDoesNotAnswer() async throws {
        let engine = try TimelineEngine()
        await read(["queued-messages": Self.message, "interactions": "[]"], with: engine)
        #expect(pending.queue?.map(\.text) == ["Then check the links"] && !pending.isStale)

        await read([:], with: engine)
        #expect(pending.queue?.count == 1 && pending.asks == [] && pending.isStale)

        await read(["queued-messages": "[]", "interactions": "[]"], with: engine)
        #expect(pending.queue == [] && !pending.isStale)
    }

    @Test func sendsAQueuedMessageOnceHoweverOftenItsPressed() async throws {
        await read(
            ["queued-messages": Self.message, "interactions": "[]", "send": "{}"],
            with: try TimelineEngine())
        let message = try #require(pending.queue?.first)
        QueueStub.sent = 0
        async let first: Void = pending.sendNow(message)
        async let second: Void = pending.sendNow(message)
        _ = await (first, second)
        #expect(QueueStub.sent == 1 && pending.failure == nil)
    }

    /// Nothing is known then, and the page may have it.
    @Test func leavesItToThePageWithoutAFirstAnswer() async throws {
        await read([:], with: try TimelineEngine())
        #expect(pending.queue == nil && pending.asks == nil && pending.isForPage)
    }
}
