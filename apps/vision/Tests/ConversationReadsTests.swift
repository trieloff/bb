import Foundation
import Testing

@testable import BBVision

/// A server with one thread, some of whose answers get lost or are refused.
private final class ReadsStub: URLProtocol, @unchecked Sendable {
    static let host = "reads.example.test"
    /// What the next requests for the thread itself get: a status, or 0 for none at all.
    nonisolated(unsafe) static var trouble: [Int] = []
    nonisolated(unsafe) static var asked = 0
    nonisolated(unsafe) static var place = "ready"
    /// Whether much came since the person was there.
    nonisolated(unsafe) static var hasNews = false

    override class func canInit(with request: URLRequest) -> Bool { request.url?.host() == host }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    /// So much that it takes a while to draw.
    private static let news = (2...300).map { seq in
        let isTyped = seq == 2
        let words = String(repeating: "The **tide** is `in`. ", count: isTyped ? 1 : 100)
        let request = #"{"isGrouped":false,"kind":"message","status":"accepted"}"#
        return """
            ,{"id":"row_\(seq)","threadId":"thr_1","turnId":"turn_\(seq)","sourceSeqStart":\(seq),
             "sourceSeqEnd":\(seq),"startedAt":\(seq),"createdAt":\(seq),"kind":"conversation",
             "messageSeq":\(seq),"attachments":null,"role":"\(isTyped ? "user" : "assistant")",
             "text":"\(words)","turnRequest":\(isTyped ? request : "null"),"initiator":"user","mentions":[],
             "senderThreadId":null,"systemMessageKind":"unlabeled","systemMessageSubject":null}
            """
    }.joined()

    private static var answers: [String: String] { [
        "timeline": """
            {"contextBoundarySeq":null,"completedTurnDisplay":"flat","maxSeq":1,"tag":"t:1",
             "activePromptMode":null,"activeThinking":null,"activeWorkflows":[],"activeBackgroundCommands":[],
             "pendingSteers":[],"pendingTodos":null,"extensionStates":{},"providerCommands":null,
             "sessionOptions":null,"modelFallback":null,"contextWindowUsage":null,
             "timelinePage":{"returnedSegmentCount":1,"olderCursor":null,"historySnapshot":"s","olderRowsSourceSeqEnd":null},
             "rows":[{"id":"row_1","threadId":"thr_1","turnId":"turn_1","sourceSeqStart":1,"sourceSeqEnd":1,
              "startedAt":1,"createdAt":1,"kind":"conversation","messageSeq":1,"attachments":null,
              "role":"assistant","text":"The tide is out.","turnRequest":null}\(hasNews ? news : "")]}
            """,
        "interactions": "[]", "queued-messages": "[]", "providers": "[]",
        "shell-summary": #"{"plugins":[]}"#,
        "events": #"[{"seq":2,"data":{"originPluginId":null}}]"#,
    ] }

    private var answer: (status: Int, body: String) {
        switch request.url!.lastPathComponent {
        case "thr_1":
            Self.asked += 1
            if !Self.trouble.isEmpty { return (Self.trouble.removeFirst(), "{}") }
            return (
                200,
                """
                {"id":"thr_1","projectId":"p","providerId":"codex","status":"idle",
                 "runtime":{"displayStatus":"idle"},"updatedAt":1,"latestAttentionAt":\(Self.hasNews ? 300 : 1),"lastReadAt":1,
                 "statusChangedAt":1,"archivedAt":null,"environmentId":"env_1"}
                """
            )
        case "env_1": return (200, #"{"status":"\#(Self.place)","hostLifecycle":"active"}"#)
        case let name: return Self.answers[name].map { (200, $0) } ?? (404, "{}")
        }
    }

    override func startLoading() {
        let (status, body) = answer
        guard status > 0 else {
            client?.urlProtocol(self, didFailWithError: URLError(.networkConnectionLost))
            return
        }
        client?.urlProtocol(
            self,
            didReceive: HTTPURLResponse(
                url: request.url!, statusCode: status, httpVersion: nil,
                headerFields: ["content-type": "application/json"])!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}

/// What becomes of a thread when the server can't be reached, or doesn't have it.
@MainActor
@Suite(.serialized)
final class ConversationReadsTests {
    private let conversation: Conversation
    private var following: Task<Void, Never>?

    init() {
        URLProtocol.registerClass(ReadsStub.self)
        ReadsStub.trouble = []
        ReadsStub.asked = 0
        ReadsStub.place = "ready"
        ReadsStub.hasNews = false
        let model = AppModel(
            defaults: UserDefaults(suiteName: "ConversationReadsTests")!,
            credentials: CredentialStore(service: "ConversationReadsTests"))
        conversation = Conversation(
            threadID: "thr_1", projectID: nil,
            session: model.session(
                for: ServerProfile(
                    id: "p", label: "P", serverURL: URL(string: "http://\(ReadsStub.host)")!,
                    mode: .direct)))
        conversation.patience = .milliseconds(50)
    }

    private func follow(with trouble: [Int] = []) {
        ReadsStub.trouble = trouble
        following = Task { [conversation] in await conversation.follow() }
    }

    /// It stayed empty until it was opened again.
    @Test func goesOnAfterTheFirstReadIsLost() async throws {
        defer { following?.cancel() }
        follow(with: [0, 500])
        #expect(await soon { conversation.phase == .ready })
        #expect(conversation.entries.map(\.id) == ["row_1"])
        #expect(ReadsStub.asked >= 3 && conversation.about?.isClosed == false)
    }

    /// It was done with arriving before it showed anything, and opened at its end.
    @Test func opensAtWhatIsNew() async throws {
        defer { following?.cancel() }
        ReadsStub.hasNews = true
        follow()
        #expect(await soon { conversation.phase == .ready })
        let new = conversation.entries.first { $0.isDivider }
        #expect(new != nil && conversation.aim?.id == new?.id)
    }

    /// Opening or closing an iPhone Duo makes the thread's view anew, which began at the end.
    @Test func staysWhereThePersonReadsInTheNextView() async throws {
        defer { following?.cancel() }
        ReadsStub.hasNews = true
        follow()
        #expect(await soon { conversation.phase == .ready })
        conversation.keepPlace()
        let new = try #require(conversation.aim)
        #expect(new.depth == 0, "At the end there's nothing to keep")

        conversation.whereabouts = { ("row_100", 0.25) }
        conversation.keepPlace()
        following?.cancel()
        #expect(await soon { !conversation.isFollowed })
        let asked = ReadsStub.asked
        follow()
        #expect(await soon { ReadsStub.asked > asked })
        try await Task.sleep(for: .milliseconds(100))
        #expect(conversation.aim?.id == "row_100" && conversation.aim?.depth == 0.25)

        // Who comes another time is led to what's new again.
        following?.cancel()
        #expect(await soon { !conversation.isFollowed })
        #expect(conversation.aim == nil)

        // So is who comes long after the view that was to go on never came.
        follow()
        #expect(await soon { conversation.isFollowed })
        conversation.keepPlace(for: .zero)
        #expect(conversation.aim?.id == "row_100")
        following?.cancel()
        #expect(await soon { !conversation.isFollowed })
        #expect(conversation.aim == nil)
    }

    @Test func saysThatItIsCutOffOnlyAfterAWhile() async throws {
        defer { following?.cancel() }
        follow(with: Array(repeating: 0, count: 5))
        #expect(!conversation.isCutOff)
        #expect(await soon { conversation.isCutOff })
        #expect(conversation.phase == .loading, "It's given up")
        #expect(await soon { conversation.phase == .ready })
    }

    /// Nobody can show it, so there's no use in asking again and again.
    @Test(arguments: [404, 501]) func saysThatItIsGone(status: Int) async throws {
        defer { following?.cancel() }
        follow(with: Array(repeating: status, count: 50))
        #expect(await soon { conversation.phase == .gone })
        let asked = ReadsStub.asked
        try await Task.sleep(for: .milliseconds(300))
        #expect(ReadsStub.asked <= asked + 1)
    }

    @Test func leavesWhatItCannotReadToThePage() async throws {
        defer { following?.cancel() }
        follow(with: Array(repeating: 400, count: 50))
        #expect(await soon { if case .failed = conversation.phase { true } else { false } })
    }

    @Test func stopsWithTheOneWhoLooks() async throws {
        follow(with: Array(repeating: 0, count: 500))
        #expect(await soon { ReadsStub.asked > 1 })
        following?.cancel()
        await following?.value
        try await Task.sleep(for: .milliseconds(200))
        let asked = ReadsStub.asked
        try await Task.sleep(for: .milliseconds(500))
        #expect(ReadsStub.asked == asked)
    }

    /// The place is gone, and the thread isn't archived.
    @Test func closesOnceItsPlaceIsGone() async throws {
        defer { following?.cancel() }
        ReadsStub.place = "destroyed"
        follow()
        #expect(await soon { conversation.about?.isClosed == true && conversation.phase == .ready })
        #expect(conversation.about?.isArchived == false)
    }

    @Test(arguments: [(401, false), (401, true), (503, false), (429, false)])
    func knowsWhatMayStillCome(status: Int, signsIn: Bool) {
        let outlook = Conversation.Outlook(
            after: ThreadBoard.RequestFailure(status: status), signsInItself: signsIn)
        #expect(outlook == (status == 401 && !signsIn ? .page : .later))
    }
}
