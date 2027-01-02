import Foundation
import Observation

/// What waits in a thread: its agent for an answer, and messages to be sent.
@MainActor
@Observable
final class Pending {
    /// What the agent stopped for, the first first. Nil if the app can't make
    /// anything of it, and the page has to ask.
    private(set) var asks: [ThreadAsk]? = []
    /// Nil if the app can't make anything of it, and the page has to show it.
    private(set) var queue: [QueuedMessage]? = []
    /// What the person chose, by request, until the agent has it.
    private(set) var chosen: [String: String] = [:]
    /// Why the last thing the person did wasn't done.
    private(set) var failure: String?

    /// Reads the thread again.
    @ObservationIgnored var reload: (() async -> Void)?
    @ObservationIgnored private let path: String
    @ObservationIgnored private let session: ServerSession
    /// The queue as the server has it.
    @ObservationIgnored private var list = "[]"
    private(set) var status = ""
    /// Those on their way out of the queue.
    @ObservationIgnored private var leaving: Set<QueuedMessage.ID> = []
    @ObservationIgnored private var reads = 0
    @ObservationIgnored private var lastRead = 0
    /// Whether the server didn't answer the last time, so that this is older.
    @ObservationIgnored private(set) var isStale = false

    init(threadID: String, session: ServerSession) {
        path = "threads/\(threadID)"
        self.session = session
    }

    /// The request to show. One with a view of its own in the page keeps all of
    /// them there.
    var ask: ThreadAsk? {
        isForPage ? nil : asks?.first
    }

    /// Whether the page has to ask.
    var isForPage: Bool { asks?.contains { $0.isForPage } ?? true }

    /// Whether the agent is at work, and could take a message in between.
    var isRunning: Bool { status == "active" }

    /// What goes as soon as it can, in that order. The conversation has it at its end.
    var waiting: [QueuedMessage] { (queue ?? []).filter(\.isInConversation) }

    /// The rest: what goes at some time, or couldn't go.
    var hidden: [QueuedMessage] { (queue ?? []).filter { !$0.isInConversation } }

    func isBusy(_ ask: ThreadAsk) -> Bool { ask.isAnswered || chosen[ask.id] != nil }

    // MARK: - Reading

    struct Lists: Sendable {
        let interactions, queue: String?
        fileprivate let turn: Int
    }

    func fetch() async -> Lists {
        reads += 1
        let turn = reads
        async let interactions = text("interactions")
        async let queue = text("queued-messages")
        return await Lists(interactions: interactions, queue: queue, turn: turn)
    }

    private func text(_ part: String) async -> String? {
        guard let data = try? await send("GET", part) else { return nil }
        return String(decoding: data, as: UTF8.self)
    }

    /// Answers whether the person has something new in the queue.
    @discardableResult
    func show(
        _ lists: Lists, status: String, displayStatus: String, with engine: TimelineEngine
    ) async -> Bool {
        var asks: [ThreadAsk]?
        var queue: [QueuedMessage]?
        if let list = lists.interactions { asks = try? await engine.asks(list) }
        if let list = lists.queue { queue = try? await engine.queue(list, status: status) }
        // One that took longer has nothing to say any more.
        guard lists.turn > lastRead else { return false }
        // Without an answer everything is as it was, as far as anyone knows.
        if lastRead > 0 {
            if lists.interactions == nil { asks = self.asks }
            if lists.queue == nil { queue = self.queue }
        }
        isStale = lists.interactions == nil || lists.queue == nil
        lastRead = lists.turn
        if self.status != displayStatus { self.status = displayStatus }
        list = lists.queue ?? list
        let known = Set((self.queue ?? []).map(\.id))
        if self.asks != asks { self.asks = asks }
        if self.queue != queue { self.queue = queue }
        let left = chosen.filter { choice in asks?.contains { $0.id == choice.key } == true }
        if left != chosen { chosen = left }
        return queue?.contains { $0.isOwn && !known.contains($0.id) } == true
    }

    // MARK: - What the person does

    /// The server takes no words along with a choice, so they follow at once.
    func choose(_ choice: ThreadAsk.Choice, for ask: ThreadAsk, saying words: String? = nil) async {
        guard await answer(ask, choice.id, Data(choice.resolution.utf8)), let words else { return }
        await act("POST", "send", ThreadBoard.message(words, to: "").body)
    }

    /// Answers whether the server took it.
    @discardableResult
    func answer(
        _ ask: ThreadAsk, with answers: [String: DecisionInbox.Inquiry.Answer]
    ) async -> Bool {
        let isForPlugin = ask.isDeclinable
        guard let body = ThreadAsk.resolution(answers, forPlugin: isForPlugin) else { return false }
        return await answer(ask, "", body, by: isForPlugin ? "respond" : "resolve")
    }

    /// Puts them where the agent wants them. Answers whether the server took them.
    func add(_ values: [String: String], for ask: ThreadAsk) async -> Bool {
        guard let body = ThreadAsk.Secrets.response(values) else { return false }
        return await answer(ask, Self.entering, body, by: "respond")
    }

    /// Goes on without what a plugin asks for.
    func decline(_ ask: ThreadAsk) async { await answer(ask, Self.declining, nil, by: "cancel") }

    /// What is chosen by that, instead of one of the agent's choices.
    static let declining = "decline"
    /// The same for what was entered.
    static let entering = "respond"

    @discardableResult
    private func answer(
        _ ask: ThreadAsk, _ choice: String, _ body: Data?, by action: String = "resolve"
    ) async -> Bool {
        guard !isBusy(ask) else { return false }
        chosen[ask.id] = choice
        let isDone = await act("POST", "interactions/\(ask.id)/\(action)", body)
        if !isDone { chosen[ask.id] = nil }
        return isDone
    }

    /// Ends the run that asked.
    func stop() async { await act("POST", "stop") }

    func sendNow(_ message: QueuedMessage) async {
        guard leaving.insert(message.id).inserted else { return }
        defer { leaving.remove(message.id) }
        let isStarting = ["provisioning", "starting"].contains(status)
        await act("POST", part(message, "send"), Self.json(["mode": isStarting ? "steer" : "auto"]))
    }

    /// One after the other. Those that went along with one before are gone by then.
    func sendNow(_ messages: [QueuedMessage]) async {
        for message in messages where message.canSend {
            guard queue?.contains(where: { $0.id == message.id }) == true else { continue }
            await sendNow(message)
            if failure != nil { return }
        }
    }

    func remove(_ message: QueuedMessage) async { await act("DELETE", part(message)) }

    func edit(_ message: QueuedMessage, _ text: String, with engine: TimelineEngine) async {
        guard let body = try? await engine.editing(message.id, in: list, to: text) else { return }
        await act("PATCH", part(message), Data(body.utf8))
    }

    /// Sends it then, or as soon as the thread is ready.
    func schedule(_ message: QueuedMessage, for date: Date?) async {
        let time = date.map { Int($0.timeIntervalSince1970 * 1000) }
        await act(
            "PATCH", part(message),
            Self.json([
                "expectedUpdatedAt": Int(message.updatedAt), "sendAt": time.map { $0 as Any } ?? NSNull(),
            ]))
    }

    /// The neighbours it would have after moving that many places; nil if there
    /// is no such place.
    static func neighbours(
        of id: String, in ids: [String], movedBy steps: Int
    ) -> (previous: String?, next: String?)? {
        guard let index = ids.firstIndex(of: id), ids.indices.contains(index + steps) else { return nil }
        var ids = ids
        ids.remove(at: index)
        let place = index + steps
        return (place > 0 ? ids[place - 1] : nil, place < ids.count ? ids[place] : nil)
    }

    func move(_ message: QueuedMessage, by steps: Int) async {
        let ids = (queue ?? []).map(\.id)
        guard let place = Self.neighbours(of: message.id, in: ids, movedBy: steps) else { return }
        await act(
            "PATCH", part(message, "order"),
            Self.json([
                "previousQueuedMessageId": place.previous.map { $0 as Any } ?? NSNull(),
                "nextQueuedMessageId": place.next.map { $0 as Any } ?? NSNull(),
            ]))
    }

    /// How many at the start of the queue go in one message.
    private var grouped: Int {
        guard let queue, !queue.isEmpty else { return 0 }
        return min(queue.count, (queue.firstIndex { !$0.isWithNext } ?? queue.count - 1) + 1)
    }

    /// Whether it goes in one message with all before it.
    func isTogether(upTo message: QueuedMessage) -> Bool {
        queue?.firstIndex { $0.id == message.id }.map { $0 > 0 && $0 < grouped } ?? false
    }

    /// Has the queue up to it go in one message, or only up to the one before.
    func group(upTo message: QueuedMessage, _ isTogether: Bool) async {
        let ids = (queue ?? []).map(\.id)
        guard let place = ids.firstIndex(of: message.id), place > 0 else { return }
        let last = isTogether ? place : place - 1
        await act(
            "PATCH", "queued-messages/group-boundary",
            Self.json([
                "expectedGroupedPrefixQueuedMessageIds": Array(ids[...last]),
                "groupBoundaryQueuedMessageId": ids[last],
            ]))
    }

    /// Keeps it from being sent while the person is at it.
    func hold(_ message: QueuedMessage) async {
        struct Hold: Decodable { let leaseMs: Double }
        let path = part(message, "edit-hold")
        while !Task.isCancelled {
            guard let data = try? await send("POST", path),
                let hold = try? JSONDecoder().decode(Hold.self, from: data)
            else { break }
            try? await Task.sleep(for: .milliseconds(max(1000, hold.leaseMs / 2)))
        }
        // The task that ends here can't ask for anything any more.
        Task { _ = try? await self.send("DELETE", path) }
    }

    func forgetFailure() { failure = nil }

    // MARK: - The server

    private func part(_ message: QueuedMessage, _ action: String? = nil) -> String {
        (["queued-messages", message.id] + [action].compactMap { $0 }).joined(separator: "/")
    }

    private static func json(_ value: [String: Any]) -> Data? {
        try? JSONSerialization.data(withJSONObject: value, options: .sortedKeys)
    }

    @discardableResult
    private func act(_ method: String, _ part: String, _ body: Data? = nil) async -> Bool {
        failure = nil
        do {
            _ = try await send(method, part, body)
        } catch {
            failure = error.localizedDescription
        }
        let isDone = failure == nil
        await reload?()
        return isDone
    }

    private func send(_ method: String, _ part: String, _ body: Data? = nil) async throws -> Data {
        try await ThreadBoard.send(
            .init(method: method, path: "\(path)/\(part)", body: body), session)
    }
}
