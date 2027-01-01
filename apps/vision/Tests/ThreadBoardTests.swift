import Foundation
import Testing
import os

@testable import BBVision

/// A server with one thread and the Decisions plugin, in place of the network.
private final class BoardStub: URLProtocol, @unchecked Sendable {
    static let host = "board.example.test"
    nonisolated(unsafe) static var isCoordinator = false
    nonisolated(unsafe) static var isSettled = false
    /// How many requests to snooze don't get through first.
    nonisolated(unsafe) static var refusals = 0
    /// What's asked next has its answer wait, with what was so then, until it's let go.
    private static let held = OSAllocatedUnfairLock(initialState: (next: String?.none, waits: false))
    private var waiting: Timer?

    static func hold(_ method: String) { held.withLock { $0 = (method, true) } }
    static func letGo() { held.withLock { $0 = (nil, false) } }
    /// Whether it was asked, and its answer waits.
    static var holds: Bool { held.withLock { $0.waits && $0.next == nil } }
    /// What waits, and the plugin's notes about the thread; nil without either.
    nonisolated(unsafe) static var inbox: String?
    nonisolated(unsafe) static var notes: String?
    /// What the plugin answers about its coordinators, where it's not the usual.
    nonisolated(unsafe) static var coordinatorsStatus: Int?
    /// Up to when the thread was read, if somebody was there.
    nonisolated(unsafe) static var readAt: Int?
    /// Which threads were sent something, and for which that fails.
    nonisolated(unsafe) static var messages: [String] = []
    nonisolated(unsafe) static var unknown: Set<String> = []

    override class func canInit(with request: URLRequest) -> Bool { request.url?.host() == host }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() { waiting?.invalidate() }

    private static var thread: String {
        """
        {"id":"t","projectId":"p","title":"T","runtime":{"displayStatus":"idle"},"latestAttentionAt":1,
         "lastReadAt":\(readAt.map(String.init) ?? "null"),"updatedAt":1
        """
    }

    override func startLoading() {
        let url = request.url!
        let method = url.lastPathComponent
        let thread = url.deletingLastPathComponent().lastPathComponent
        let body: String? =
            switch method {
            case "sidebar-bootstrap":
                """
                {"projects":[{"id":"p","name":"P","threads":[\(Self.isSettled ? "" : Self.thread + "}")]}],
                 "personalProject":{"id":"personal","name":"Personal","threads":[]}}
                """
            case "threads":
                Self.isSettled
                    ? "[\(Self.thread),\"archivedAt\":\(Date.now.milliseconds)}]" : "[]"
            case "listCoordinators":
                #"{"result":{"coordinators":[\#(Self.isCoordinator ? #"{"threadId":"t"}"# : "")]}}"#
            case "listDecisions": Self.inbox.map { #"{"result":\#($0)}"# }
            case "plugin-metadata": url.query() == "pluginId=decisions" ? Self.notes : nil
            case "listLifecycle": #"{"result":{"rows":[]}}"#
            case "setCoordinator": #"{"result":{"ok":true}}"#
            case "snooze": #"{"result":{"ok":false,"reason":"It has work left."}}"#
            case "quickSnooze":
                #"{"result":{"snoozedUntil":2000,"rows":[{"threadId":"t","snoozedUntil":2000,"snoozedAt":1}]}}"#
            case "archive-all": #"{"ok":true,"archivedThreadIds":["t"]}"#
            case "unarchive": "{}"
            case "send": !Self.unknown.contains(thread) ? #"{"ok":true}"# : nil
            case "elsewhere": Self.thread + "}"
            default: nil
            }
        switch method {
        case "setCoordinator": Self.isCoordinator = true
        case "archive-all": Self.isSettled = true
        case "unarchive": Self.isSettled = false
        case "send": Self.messages.append(thread)
        default: break
        }
        let isRefused = method == "quickSnooze" && Self.refusals > 0
        if isRefused { Self.refusals -= 1 }
        let status =
            (method == "listCoordinators" ? Self.coordinatorsStatus : nil)
            ?? (isRefused ? 503 : body == nil ? 404 : 200)
        let isHeld = Self.held.withLock { held in
            guard held.next == method else { return false }
            held.next = nil
            return true
        }
        guard isHeld else { return answer(status, body ?? "{}") }
        // This thread has all the others to answer meanwhile.
        let timer = Timer(timeInterval: 0.01, repeats: true) { [self] timer in
            guard !Self.holds else { return }
            timer.invalidate()
            answer(status, body ?? "{}")
        }
        waiting = timer
        RunLoop.current.add(timer, forMode: RunLoop.current.currentMode ?? .default)
    }

    private func answer(_ status: Int, _ body: String) {
        client?.urlProtocol(
            self,
            didReceive: HTTPURLResponse(
                url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!,
            cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}

@MainActor
@Suite(.serialized)
struct ThreadBoardTests {
    private let board = ThreadBoard()

    init() async {
        URLProtocol.registerClass(BoardStub.self)
        BoardStub.isCoordinator = false
        BoardStub.isSettled = false
        BoardStub.letGo()
        BoardStub.refusals = 0
        BoardStub.inbox = nil
        BoardStub.notes = nil
        BoardStub.coordinatorsStatus = nil
        BoardStub.readAt = nil
        BoardStub.messages = []
        BoardStub.unknown = []
        let profile = ServerProfile(
            id: "board", label: "Board", serverURL: URL(string: "http://\(BoardStub.host)")!,
            mode: .direct)
        // No test takes as long, so only the one that wants it sees the offer go.
        board.undoTime = .seconds(600)
        board.attach(
            ServerSession(
                profile: profile, credentials: CredentialStore(service: "ThreadBoardTests"),
                client: ConnectClient()))
        await board.refresh()
    }

    @Test func sendsAReplyToSeveralOnce() async throws {
        let threads = board.threads
        let reply = GroupReply()
        reply.text = "Thank you"
        let first = reply.send(to: threads, on: board)
        #expect(reply.send(to: threads, on: board) == nil)
        await first?.value
        #expect(BoardStub.messages == ["t"] && board.unsentReplies.isEmpty)
    }

    private func thread(_ id: String) -> ThreadSummary {
        ThreadSummary(
            id: id, projectID: "p", projectName: "P", title: id, state: .idle, isUnread: false,
            isPinned: false, updatedAt: .now)
    }

    /// Nobody gets it twice, and nobody else what was meant for these.
    @Test func bringsBackAReplyForThoseThatDidNotGetIt() async throws {
        let (one, two, three) = (thread("t"), thread("two"), thread("three"))
        func begun(for threads: ThreadSummary...) -> String {
            let reply = GroupReply()
            reply.begin(for: threads, on: board)
            return reply.text
        }
        BoardStub.unknown = ["two", "three"]
        let reply = GroupReply()
        reply.text = "Thank you"
        #expect(await reply.send(to: [one, two, three], on: board)?.value == ["two", "three"])
        #expect(begun(for: two, three) == "Thank you" && begun(for: two) == "Thank you")
        #expect(begun(for: one, two) == "" && begun(for: one) == "")

        // One that's left out of the next try still lacks it.
        BoardStub.unknown = ["three"]
        reply.begin(for: [two], on: board)
        #expect(await reply.send(to: [two], on: board)?.value == [])
        #expect(begun(for: two) == "" && begun(for: three) == "Thank you")
        #expect(BoardStub.messages.sorted() == ["t", "three", "two", "two"])
    }

    /// Those threads are another server's.
    @Test func leavesAReplyBehindWithItsServer() async throws {
        BoardStub.unknown = ["lost"]
        BoardStub.hold("sidebar-bootstrap")
        let reply = GroupReply()
        reply.text = "Thank you"
        let sending = reply.send(to: [thread("lost")], on: board)
        // It still reads the list again.
        #expect(await soon { board.actionFailure != nil && BoardStub.holds })
        board.attach(nil)
        BoardStub.letGo()
        #expect(await sending?.value == [])
        #expect(board.unsentReplies.isEmpty)
    }

    /// A list that didn't come isn't an empty one.
    @Test(arguments: [(503, false), (404, true), (200, true)])
    func knowsWhetherTheCoordinatorsCame(status: Int, knows: Bool) async throws {
        let session = try #require(board.session)
        board.attach(nil)
        #expect(!board.knowsCoordinators && !board.hasLoaded)
        BoardStub.coordinatorsStatus = status
        board.attach(session)
        await board.refresh()
        #expect(board.hasLoaded && board.knowsCoordinators == knows)
    }

    /// It was half a minute, in which everything looked like an ordinary thread.
    @Test func asksSoonForTheFirstListOfCoordinators() async throws {
        let session = try #require(board.session)
        board.attach(nil)
        BoardStub.isCoordinator = true
        BoardStub.coordinatorsStatus = 500
        board.attach(session)
        let watching = Task { await board.watch() }
        defer { watching.cancel() }
        #expect(await soon { board.hasLoaded })
        #expect(!board.knowsCoordinators)
        BoardStub.coordinatorsStatus = nil
        #expect(await soon { board.knowsCoordinators })
        #expect(board.decisions?.coordinators["t"] != nil)
    }

    /// The list was being read when the thread was, and had it unread for ten seconds more.
    @Test func showsAtOnceThatAThreadWasRead() async throws {
        #expect(board.thread("t")?.state == .unread)
        BoardStub.hold("sidebar-bootstrap")
        let read = Task { await board.refresh() }
        #expect(await soon { BoardStub.holds })
        BoardStub.readAt = 5
        let learning = Task { await board.learn("t", readAt: 5) }
        #expect(await soon { board.thread("t")?.isUnread == false })
        BoardStub.letGo()
        await read.value
        #expect(board.thread("t")?.isUnread == false, "The older answer brings it back")
        await learning.value
        #expect(board.thread("t")?.state == .idle)

        // Somebody marks it as unread again, on another device.
        BoardStub.readAt = nil
        await board.refresh()
        #expect(board.thread("t")?.isUnread == true)
    }

    /// A read that began before a change ends after it, with the old state.
    @Test func seesAChangeMadeDuringARead() async throws {
        let thread = try #require(board.thread("t"))
        #expect(board.decisions?.coordinators.isEmpty == true)
        BoardStub.hold("listCoordinators")
        let read = Task { await board.refreshAll() }
        #expect(await soon { BoardStub.holds })
        let change = Task { await board.perform(.setCoordinator(true), on: thread) }
        #expect(await soon { BoardStub.isCoordinator })
        BoardStub.letGo()
        #expect(await change.value)
        #expect(board.decisions?.coordinators["t"] != nil)
        await read.value
        #expect(board.decisions?.coordinators["t"] != nil)
    }

    /// A card that goes while it asks took the answer from all others that wanted it.
    @Test func readsAThreadForThoseWhoStay() async throws {
        BoardStub.hold("elsewhere")
        let first = Task { board.readThreads(["elsewhere"]) }
        #expect(await soon { BoardStub.holds })
        first.cancel()
        board.readThreads(["elsewhere"])
        BoardStub.letGo()
        #expect(await soon { board.anyThread("elsewhere")?.title == "T" })
    }

    @Test func settlesAThreadAndTakesItBack() async throws {
        let thread = try #require(board.thread("t"))
        #expect(await board.perform(.archive, on: thread))
        #expect(board.threads.isEmpty)
        #expect(board.decisions?.settled.map(\.id) == ["t"])
        #expect(board.undoable?.message == "Settled")
        await board.undo()
        #expect(board.threads.map(\.id) == ["t"])
        #expect(board.decisions?.settled.isEmpty == true && board.undoable == nil)
    }

    @Test func offersToTakeItBackForAWhileOnly() async throws {
        let thread = try #require(board.thread("t"))
        board.undoTime = .milliseconds(100)
        #expect(await board.perform(.archive, on: thread))
        #expect(await soon { board.undoable == nil })
        #expect(board.decisions?.settled.map(\.id) == ["t"], "It's settled all the same")
    }

    /// The rest of the reading takes a while over a slow connection.
    @Test func movesAThreadBeforeReadingItAll() async throws {
        let thread = try #require(board.thread("t"))
        BoardStub.hold("listLifecycle")
        let snooze = Task {
            await board.perform(.quickSnooze(projectID: "p", pullRequest: nil), on: thread)
        }
        // After the answer, but the list wasn't read again by then.
        #expect(await soon { BoardStub.holds })
        #expect(board.undoable != nil)
        #expect(board.decisions?.snoozes["t"]?.until == Date(milliseconds: 2000))
        BoardStub.letGo()
        #expect(await snooze.value)
        #expect(board.decisions?.snoozes.isEmpty == true, "The server has the last word")
    }

    /// As while the plugin starts again, or the tunnel does.
    @Test func triesAgainWhenTheServerIsAway() async throws {
        let thread = try #require(board.thread("t"))
        BoardStub.refusals = 1
        #expect(await board.perform(.quickSnooze(projectID: "p", pullRequest: nil), on: thread))
        #expect(BoardStub.refusals == 0 && board.actionFailure == nil)
    }

    /// The person snoozed it, and its coordinator still counts the question.
    @Test func hasTheCardOfAThreadTheInboxLeavesOut() async throws {
        BoardStub.inbox = #"{"cards":[]}"#
        BoardStub.notes = """
            {"coordinatorStatus":{},"decisionCard":{"version":1,"postedAt":2000,"summary":"S","items":[
             {"id":"q","kind":"question","text":"Why?","state":"open"},{"kind":"a newer one"}]}}
            """
        await board.refreshAll()
        #expect(board.card(of: "t") == nil, "Nobody looks at it")

        let thread = ThreadReference(profileID: "board", threadID: "t", projectID: "p")
        let view = Task { await board.watchCard(of: thread) }
        #expect(await soon { board.card(of: "t") != nil })
        let card = try #require(board.card(of: "t"))
        #expect(card.summary == "S" && card.isOpen && card.items.map(\.text) == ["Why?"])
        #expect(card.subject.projectID == "p" && card.subject.date == Date(milliseconds: 2000))
        #expect(board.inbox?.count == 0, "It waits no more than before")

        // The agent took it back.
        BoardStub.notes = "{}"
        await board.refreshInbox()
        #expect(board.card(of: "t") == nil)
        view.cancel()
    }

    @Test func passesOnWhyThePluginRefused() async throws {
        let thread = try #require(board.thread("t"))
        #expect(await board.perform(.snooze(until: .now), on: thread) == false)
        #expect(board.actionFailure == "It has work left.")
        #expect(board.undoable == nil)
    }
}
