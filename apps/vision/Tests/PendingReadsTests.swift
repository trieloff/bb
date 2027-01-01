import Foundation
import Testing

@testable import BBVision

/// A server that answers at times.
private final class QueueStub: URLProtocol, @unchecked Sendable {
    static let host = "queue.example.test"
    nonisolated(unsafe) static var answers: [String: String] = [:]
    nonisolated(unsafe) static var sent = 0
    /// What it says to whatever has no answer. The app asks again after a 503.
    nonisolated(unsafe) static var refusal = 503
    /// What was asked of it besides reading, in that order.
    nonisolated(unsafe) static var acts: [String] = []

    override class func canInit(with request: URLRequest) -> Bool { request.url?.host() == host }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let url = request.url!
        let answer = Self.answers[url.lastPathComponent]
        if url.lastPathComponent == "send" { Self.sent += 1 }
        if request.httpMethod == "POST" { Self.acts.append(url.lastPathComponent) }
        client?.urlProtocol(
            self,
            didReceive: HTTPURLResponse(
                url: url, statusCode: answer == nil ? Self.refusal : 200, httpVersion: nil,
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

    @Test func choosesOnceHoweverOftenItsTapped() async throws {
        let ask = """
            [{"id":"pint_1","threadId":"thr_1","turnId":"turn_1","origin":{"kind":"provider","providerId":"codex",
              "providerThreadId":"p1","providerRequestId":"r1"},"status":"pending","statusReason":null,"createdAt":1,
              "resolvedAt":null,"resolution":null,"payload":{"kind":"approval","reason":null,
              "availableDecisions":["deny","allow_once"],"subject":{"kind":"command","itemId":"c1","command":"pnpm test",
              "cwd":"/demo","actions":[],"sessionGrant":null}}}]
            """
        await read(["queued-messages": "[]", "interactions": ask, "resolve": "{}"], with: try TimelineEngine())
        let shown = try #require(pending.ask)
        guard case .approval(let approval) = shown, let choice = approval.choices.first else {
            Issue.record("It doesn't ask")
            return
        }
        QueueStub.acts = []
        async let first: Void = pending.choose(choice, for: shown)
        async let second: Void = pending.choose(choice, for: shown)
        _ = await (first, second)
        #expect(QueueStub.acts == ["resolve"])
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

    private static let plan = """
        [{"id":"i1","threadId":"thr_1","turnId":"t1","status":"pending","statusReason":null,
          "origin":{"kind":"provider","providerId":"codex","providerThreadId":"p","providerRequestId":"r"},
          "createdAt":1,"resolvedAt":null,"resolution":null,
          "payload":{"kind":"approval","reason":null,"availableDecisions":["allow_once","deny"],
            "subject":{"kind":"plan","itemId":"p","plan":"1. Paint the gate","planFilePath":null}}}]
        """

    /// The server takes no words with a decision, so they follow, but only once it has that.
    @Test(arguments: [(true, ["resolve", "send"]), (false, ["resolve"])])
    func sendsWhatShouldChangeAfterThePlanWentBack(isTaken: Bool, acts: [String]) async throws {
        var answers = ["queued-messages": "[]", "interactions": Self.plan, "send": "{}"]
        if isTaken { answers["resolve"] = "{}" }
        await read(answers, with: try TimelineEngine())
        let ask = try #require(pending.ask)
        guard case .plan(let plan) = ask else {
            Issue.record("\(ask)")
            return
        }
        QueueStub.acts = []
        QueueStub.refusal = 409
        defer { QueueStub.refusal = 503 }
        let deny = try #require(plan.choices.first { $0.decision == .deny })
        await pending.choose(deny, for: ask, saying: "Blue, please")
        #expect(QueueStub.acts == acts)
    }

    @Test func hasAThreadsPlanAsTheInboxDoes() async throws {
        await read(["queued-messages": "[]", "interactions": Self.plan], with: try TimelineEngine())
        guard case .plan(let plan)? = pending.ask else {
            Issue.record("No plan")
            return
        }
        let thread = ThreadReference(profileID: "p", threadID: "thr_1", projectID: "proj_1")
        let entry = ThreadAsk.entry(for: plan, in: thread, called: "Harbor")
        #expect(entry.kind == .plan && entry.threadID == "thr_1" && entry.detail == "1. Paint the gate")
        #expect(entry.choices.map(\.title) == ["Start", "Read", "Change…"])
    }

    /// Nothing is known then, and the page may have it.
    @Test func leavesItToThePageWithoutAFirstAnswer() async throws {
        await read([:], with: try TimelineEngine())
        #expect(pending.queue == nil && pending.asks == nil && pending.isForPage)
    }
}
