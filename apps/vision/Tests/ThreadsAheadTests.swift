import Foundation
import Testing

@testable import BBVision

/// A server with three threads, which writes down what it's asked.
private final class AheadStub: URLProtocol, @unchecked Sendable {
    static let host = "ahead.example.test"
    nonisolated(unsafe) static var asked: [String] = []
    /// When each was last heard of, as far as it isn't the usual.
    nonisolated(unsafe) static var news: [String: Int] = [:]
    nonisolated(unsafe) static var refuses = false

    static func reads(of id: String) -> Int { asked.count { $0 == "GET threads/\(id)/timeline" } }

    override class func canInit(with request: URLRequest) -> Bool { request.url?.host() == host }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    private static func thread(_ id: String) -> String {
        """
        {"id":"\(id)","projectId":"p","providerId":"codex","status":"idle","title":"\(id)",
         "runtime":{"displayStatus":"idle"},"updatedAt":1,"latestAttentionAt":\(news[id] ?? 5),"lastReadAt":1,
         "statusChangedAt":1,"archivedAt":null,"environmentId":null,"pinnedAt":\(id == "thr_c" ? "1" : "null")}
        """
    }

    private static func row(_ seq: Int, _ id: String) -> String {
        """
        {"id":"\(id)_\(seq)","threadId":"\(id)","turnId":"turn","sourceSeqStart":\(seq),"sourceSeqEnd":\(seq),
         "startedAt":\(seq),"createdAt":\(seq),"kind":"conversation","messageSeq":\(seq),"attachments":null,
         "role":"assistant","text":"The tide is out.","turnRequest":null}
        """
    }

    private static func timeline(_ id: String) -> String {
        """
        {"contextBoundarySeq":null,"completedTurnDisplay":"flat","maxSeq":5,"tag":"t:\(news[id] ?? 5)",
         "activePromptMode":null,"activeThinking":null,"activeWorkflows":[],"activeBackgroundCommands":[],
         "pendingSteers":[],"pendingTodos":null,"extensionStates":{},"providerCommands":null,
         "sessionOptions":null,"modelFallback":null,"contextWindowUsage":null,
         "timelinePage":{"returnedSegmentCount":1,"olderCursor":null,"historySnapshot":"s","olderRowsSourceSeqEnd":null},
         "rows":[\((1...5).map { row($0, id) }.joined(separator: ","))]}
        """
    }

    override func startLoading() {
        let url = request.url!
        let path = url.path().replacing("/api/v1/", with: "")
        Self.asked.append("\(request.httpMethod ?? "GET") \(path)")
        let id = path.split(separator: "/").dropFirst().first.map(String.init) ?? ""
        let body: String? =
            switch url.lastPathComponent {
            case "sidebar-bootstrap":
                """
                {"projects":[{"id":"p","name":"P","threads":[\(["thr_a", "thr_b", "thr_c"].map(Self.thread).joined(separator: ","))]}],
                 "personalProject":{"id":"personal","name":"Personal","threads":[]}}
                """
            case "timeline": Self.refuses ? nil : Self.timeline(id)
            case "interactions", "queued-messages", "providers", "events", "threads": "[]"
            case "shell-summary": #"{"plugins":[]}"#
            case id: Self.thread(id)
            default: nil
            }
        client?.urlProtocol(
            self,
            didReceive: HTTPURLResponse(
                url: url, statusCode: body == nil ? 404 : 200, httpVersion: nil, headerFields: nil)!,
            cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data((body ?? "{}").utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}

/// What's read before the person gets to it, and in which order.
@MainActor
@Suite(.serialized)
struct ThreadsAheadTests {
    private typealias Sight = ThreadsAhead.Sight

    @Test func beginsWithThePointerThenThePinnedThenTheRestFromTheTop() {
        let sight = Sight(
            pointed: "e", listed: ["a", "b", "c", "d", "e"], pinned: ["c", "x"], ways: ["w", "a"],
            beside: ["s"], visited: ["v", "b"], current: "d")
        #expect(sight.order(within: 10) == ["e", "c", "w", "a", "s", "b", "v"])
        // What the person was at is kept in any case, and has to stay right.
        #expect(sight.order(within: 3) == ["e", "c", "w", "v", "b"])
        #expect(sight.order(within: 0) == ["e"])
        #expect(Sight(pointed: "d", current: "d").order(within: 4).isEmpty)
    }

    @Test func doesLessWithLittlePower() {
        let usual = ReadingRoom(.init(), most: 10)
        #expect(usual.threads == 10 && usual.atOnce == 2 && usual.hasCards)
        let onBattery = ReadingRoom(.init(isOnBattery: true), most: 10)
        #expect(onBattery.threads == 5 && onBattery.atOnce == 1 && onBattery.hasCards)
        let onThePhones = ReadingRoom(.init(isExpensive: true), most: 10)
        #expect(onThePhones.threads == 5 && !onThePhones.hasCards)
        for supply in [
            ReadingRoom.Supply(isSavingPower: true), .init(isHot: true), .init(isSavingData: true),
        ] {
            #expect(ReadingRoom(supply, most: 10).threads == 0)
        }
        #expect(ReadingRoom(.init(), most: 4).atOnce == 1)
    }

    @Test func laysOutTheLastAndTheNext() {
        let room = ReadingRoom(.init(), most: 10, laysOut: true)
        func stage(_ pointed: String? = nil, now: [String] = []) -> [String] {
            ThreadsAhead.stage(
                ready: ["a", "b", "c", "d", "v"], pointed: pointed, visited: ["x", "v", "w", "u"],
                current: "x", now: now, room)
        }
        #expect(stage() == ["x", "v", "w", "a", "b", "c"])
        // Those that are laid out stay before others.
        #expect(stage("d", now: ["c", "b"]) == ["x", "v", "w", "d", "b", "c"])
        #expect(ReadingRoom(.init(), laysOut: false).next == 0)
        #expect(ReadingRoom(.init(isSavingPower: true), laysOut: true).next == 0)
    }

    @Test func readsAgainWhenTheBoardHasNews() {
        func version(
            attention: Double = 1, read: Double = 1, updated: Double = 1, runs: Bool = false
        ) -> ThreadsAhead.Version {
            .init(
                ThreadSummary(
                    id: "a", projectID: "p", projectName: "P", title: "A", state: runs ? .running : .idle,
                    isUnread: false, isPinned: false, updatedAt: Date(timeIntervalSince1970: updated),
                    attentionAt: Date(timeIntervalSince1970: attention),
                    readAt: Date(timeIntervalSince1970: read)))
        }
        let soon = Duration.seconds(5)
        #expect(!version().isOutdated(by: version(), after: .seconds(900), isPointed: true))
        #expect(version().isOutdated(by: version(attention: 2), after: soon, isPointed: false))
        #expect(version().isOutdated(by: version(read: 2), after: soon, isPointed: false))
        let working = version(runs: true)
        let next = version(updated: 2, runs: true)
        #expect(!working.isOutdated(by: next, after: soon, isPointed: false))
        #expect(working.isOutdated(by: next, after: soon, isPointed: true))
        #expect(working.isOutdated(by: next, after: .seconds(60), isPointed: false))
    }

    // MARK: - With a server

    @MainActor
    private struct Stage {
        let conversations = PageConversation()
        let board = ThreadBoard()
        let ahead: ThreadsAhead

        init() async {
            URLProtocol.registerClass(AheadStub.self)
            AheadStub.asked = []
            AheadStub.news = [:]
            AheadStub.refuses = false
            let profile = ServerProfile(
                id: "ahead", label: "Ahead", serverURL: URL(string: "http://\(AheadStub.host)")!, mode: .direct)
            let session = ServerSession(
                profile: profile, credentials: CredentialStore(service: "ThreadsAheadTests"),
                client: ConnectClient())
            board.attach(session)
            conversations.make = { [board] in
                let conversation = Conversation(threadID: $0.threadID, projectID: nil, session: session)
                let id = $0.threadID
                conversation.readBefore = { board.thread(id)?.readAt }
                return conversation
            }
            // When the Mac's memory runs short, it would rest for longer than a test waits.
            ahead = ThreadsAhead(
                conversations: conversations, board: board, profileID: "ahead", supply: { .init() }, pressure: nil)
            await board.refresh()
            ahead.order(.list(.work)) { ["thr_a", "thr_b", "thr_c"] }
            places.tab = .work
            ahead.places = places
            ahead.isOn = true
        }

        let places = AppPlaces(tab: .work)

        func isReady(_ id: String) -> Bool { conversations.readied(id)?.isPrepared == true }
        func reference(_ id: String) -> ThreadReference {
            ThreadReference(profileID: "ahead", threadID: id, projectID: nil)
        }
    }

    /// Reading ahead gives way to everything else, and on a small Mac that's all the other tests.
    private let patience = Duration.seconds(180)

    @Test func tellsNobodyThatTheThreadsWereRead() async throws {
        let stage = await Stage()
        for id in ["thr_a", "thr_b", "thr_c"] { stage.ahead.see(id, in: .list(.work)) }
        #expect(await soon(within: patience) { ["thr_a", "thr_b", "thr_c"].allSatisfy(stage.isReady) })
        let about = AheadStub.asked.filter { $0.contains("thr_") }
        let changing = about.filter { !$0.hasPrefix("GET ") }
        #expect(!about.isEmpty && changing.isEmpty, "\(changing)")
        #expect(stage.board.threads.count(where: \.isUnread) == 3)
        // The pinned one comes first.
        #expect(about.first { $0.hasSuffix("/timeline") }?.contains("thr_c") == true)
        #expect(stage.conversations.current == nil && stage.conversations.visited.isEmpty)
    }

    /// It's right from the first frame: read, and at the line above what's new.
    @Test func opensWhatWasReadAheadAtWhatIsNew() async throws {
        let stage = await Stage()
        stage.ahead.see("thr_a", in: .list(.work))
        #expect(await soon(within: patience) { stage.isReady("thr_a") })
        let reading = AheadStub.reads(of: "thr_a")
        stage.conversations.show(stage.reference("thr_a"))
        let conversation = try #require(stage.conversations.current)
        #expect(conversation.phase == .ready && conversation.entries.count == 6)
        let aim = try #require(conversation.aim)
        #expect(conversation.entries.first { $0.isDivider }?.id == aim.id)

        let following = Task { await conversation.follow() }
        defer { following.cancel() }
        #expect(await soon(within: patience) { AheadStub.reads(of: "thr_a") > reading })
        try await Task.sleep(for: .milliseconds(300))
        #expect(conversation.aim == aim && conversation.entries.count == 6, "It moves once more")
    }

    @Test func readsOnlyWhatHasNewsAgain() async throws {
        let stage = await Stage()
        for id in ["thr_a", "thr_b"] { stage.ahead.see(id, in: .list(.work)) }
        #expect(await soon(within: patience) { stage.isReady("thr_a") && stage.isReady("thr_b") })
        await stage.board.refresh()
        try await Task.sleep(for: .milliseconds(500))
        #expect(AheadStub.reads(of: "thr_a") == 1 && AheadStub.reads(of: "thr_b") == 1)
        AheadStub.news["thr_b"] = 6
        await stage.board.refresh()
        #expect(await soon(within: patience) { AheadStub.reads(of: "thr_b") > 1 && stage.isReady("thr_b") })
        #expect(AheadStub.reads(of: "thr_a") == 1)
    }

    @Test func leavesAloneWhatCouldNotBeRead() async throws {
        let stage = await Stage()
        AheadStub.refuses = true
        stage.ahead.see("thr_a", in: .list(.work))
        #expect(await soon(within: patience) { AheadStub.reads(of: "thr_a") > 0 })
        try await Task.sleep(for: .milliseconds(800))
        #expect(AheadStub.reads(of: "thr_a") == 1)
        #expect(stage.conversations.readied("thr_a")?.phase == .loading, "It's given up for good")
    }

    @Test func givesTheMemoryBack() async throws {
        let stage = await Stage()
        stage.ahead.see("thr_a", in: .list(.work))
        #expect(await soon(within: patience) { stage.isReady("thr_a") })
        stage.conversations.show(stage.reference("thr_b"))
        stage.ahead.letGo()
        #expect(stage.conversations.readied("thr_a") == nil)
        #expect(stage.conversations.current?.threadID == "thr_b")
        stage.ahead.point(at: "thr_a", true)
        try await Task.sleep(for: .milliseconds(400))
        #expect(stage.conversations.readied("thr_a") == nil, "It takes the memory again at once")
    }

    @Test func letsGoOfWhatIsOutOfSight() async throws {
        let stage = await Stage()
        stage.ahead.see("thr_a", in: .list(.work))
        #expect(await soon(within: patience) { stage.isReady("thr_a") })
        stage.ahead.lose("thr_a", in: .list(.work))
        #expect(await soon(within: patience) { stage.conversations.readied("thr_a") == nil })
    }
}
