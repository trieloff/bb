import Foundation
import Observation

/// The automations of all threads: when they start an agent next, and what else there's to do
/// with them.
@MainActor
@Observable
final class Agenda {
    typealias Item = UpNext.Automation

    /// The clock alone means later.
    nonisolated static let symbol = UpNext.Automation.symbol

    /// The next one first.
    private(set) var items: [Item] = []
    /// Those that were asked for so far, without the ones that had their one time.
    private(set) var all: [Automation] = [] {
        didSet {
            guard isFromUpNext else { return show(Self.items(all, names)) }
            // What bb-decisions said is from before that.
            if Self.items(all, names) != Self.items(oldValue, names) {
                nextRead = .now
                changes += 1
            }
        }
    }
    /// How often what's next has to be asked for again, sooner than usual.
    private(set) var changes = 0
    /// How often the server said that something of a project's changed.
    private(set) var news: [String: Int] = [:]
    /// Those the server is at work on.
    var busy: Set<String> { Set(waiting.keys) }
    /// How much each of them is still to do.
    private var waiting: [String: Int] = [:]
    /// How often what the server said may have been missed.
    private(set) var gaps = 0
    /// Those that were told to run, by when they last changed: the plugin says so only of a run
    /// that's due.
    private var started: [String: Date] = [:]

    @ObservationIgnored private var send: ((ThreadBoard.Request) async throws -> Data)?
    /// Changes with each server.
    @ObservationIgnored private var visit = 0
    @ObservationIgnored private var names: [String: String] = [:]
    @ObservationIgnored private var nextRead = ContinuousClock.now
    /// Whether `items` are what bb-decisions said, and if it has more of them.
    @ObservationIgnored private var isFromUpNext = false
    @ObservationIgnored private var hasMore = false
    /// What the server had said when each list was asked for, by the project or thread.
    @ObservationIgnored private var known: [String: Mark] = [:]

    private struct Mark: Equatable { let news, gaps: Int }
    @ObservationIgnored private var last: Task<Void, Never>?

    /// The answer has every automation there ever was, so it isn't asked for often.
    private static let interval: Duration = .seconds(300)

    func attach(_ session: ServerSession?) {
        attach(sending: session.map { session in
            { request in
                await session.prepare()
                return try await ThreadBoard.send(request, session)
            }
        })
    }

    func attach(sending send: ((ThreadBoard.Request) async throws -> Data)?) {
        self.send = send
        visit += 1
        (isFromUpNext, hasMore, items) = (false, false, [])
        (all, names, news, waiting, started) = ([], [:], [:], [:], [:])
        known = [:]
        nextRead = .now
        last = nil
    }

    /// Has the next read ask the server, whenever the last one was.
    func readSoon() { nextRead = .now }

    private func show(_ new: [Item]) { if new != items { items = new } }

    /// What's next in all threads, only for a view that shows it. bb-decisions says that in a
    /// few kilobytes. Without it, or with an older one, it takes everything there ever was.
    func read() async {
        let runsShort = hasMore && items.first.map { $0.date <= .now } ?? true
        guard ContinuousClock.now >= nextRead || runsShort else { return }
        nextRead = .now + Self.interval
        await inTurn { [self] in
            do {
                guard let next = try await ask(ThreadBoard.rpc("listUpNext"), Self.upNext) else { return }
                if let new = next.items {
                    (isFromUpNext, hasMore) = (true, next.hasMore)
                    return show(new)
                }
                if next.isUnread {
                    nextRead = .now
                    return
                }
            } catch is ThreadBoard.RequestFailure {
            } catch is DecodingError {
            } catch {
                nextRead = .now
                return
            }
            do {
                guard let (rows, names) = try await ask(AutomationCall.overview, Self.overview) else { return }
                (isFromUpNext, hasMore, self.names) = (false, false, names)
                all = rows
            } catch {
                // One out of reach for a moment still has them, and is asked again soon.
                if (error as? ThreadBoard.RequestFailure)?.isMissing == true {
                    (isFromUpNext, hasMore) = (false, false)
                    all = []
                } else if !(error is DecodingError) {
                    nextRead = .now
                }
            }
        }
    }

    /// Those of one thread's page. What the server has said nothing new of isn't asked for again,
    /// but for `anew`.
    func read(_ scope: AutomationScope, anew: Bool = false) async {
        for id in scope.places.sorted() { await read(project: id, anew: anew) }
        let id = scope.threadID
        await merge(AutomationCall.list(writingTo: id), of: id, anew: anew) { [self] in
            news.values.reduce(0, +)
        } over: {
            $0.threadID == id
        }
    }

    private func read(project id: String, anew: Bool) async {
        await merge(AutomationCall.list(in: id), of: id, anew: anew) { [self] in
            news[id] ?? 0
        } over: {
            $0.projectID == id
        }
    }

    private func merge(
        _ call: ThreadBoard.Request, of id: String, anew: Bool, news: @escaping () -> Int,
        over isOne: @escaping (Automation) -> Bool
    ) async {
        await inTurn { [self] in
            // From before the answer, as something may change meanwhile.
            let mark = Mark(news: news(), gaps: gaps)
            guard anew || known[id] != mark, let rows = try? await ask(call, Self.list) else { return }
            known[id] = mark
            let ids = Set(rows.map(\.id))
            let new = all.filter { !isOne($0) && !ids.contains($0.id) } + rows
            if new.sorted(by: { $0.id < $1.id }) != all.sorted(by: { $0.id < $1.id }) { all = new }
        }
    }

    /// Nil for the answer of a server that was left meanwhile.
    private func ask<Answer: Sendable>(
        _ call: ThreadBoard.Request, _ decode: @escaping @Sendable (Data) throws -> Answer
    ) async throws -> Answer? {
        guard let send else { return nil }
        let visit = visit
        let data = try await send(call)
        let answer = try await Self.decoded(data, decode)
        return visit == self.visit ? answer : nil
    }

    @concurrent
    nonisolated private static func decoded<Answer: Sendable>(
        _ data: Data, _ decode: @Sendable (Data) throws -> Answer
    ) async throws -> Answer { try decode(data) }

    /// One after the other, or an answer from before a change could undo it. It goes on if the
    /// view that asked is gone.
    private func inTurn(_ work: @escaping @MainActor () async -> Void) async {
        let before = last
        let task = Task {
            await before?.value
            await work()
        }
        last = task
        await task.value
    }

    /// Something the server told all it's connected to; whatever isn't about automations is
    /// passed over.
    func hear(_ json: String) {
        struct Signal: Decodable {
            struct Payload: Decodable { let projectId: String }
            let type, pluginId: String
            let payload: Payload
        }
        guard json.contains("\"plugin-signal\""), json.contains("\"automations\""),
            let signal = try? JSONDecoder().decode(Signal.self, from: Data(json.utf8)),
            signal.type == "plugin-signal", signal.pluginId == "automations"
        else { return }
        news[signal.payload.projectId, default: 0] += 1
    }

    /// The connection is there, perhaps again.
    func reconnect() { gaps += 1 }

    func isRunning(_ one: Automation) -> Bool { one.isRunning || started[one.id] == one.changedAt }

    // MARK: - Changing them

    /// Why it didn't work, if it didn't. What's asked of one meanwhile comes after that.
    func perform(_ deed: AutomationDeed, on one: Automation) async -> String? {
        guard send != nil else { return "Can't reach bb." }
        waiting[one.id, default: 0] += 1
        let visit = visit
        var failure: String?
        await inTurn { [self] in
            guard let send, visit == self.visit else { return }
            do {
                _ = try await send(AutomationCall.request(deed, one))
                guard visit == self.visit else { return }
                if deed == .delete { all.removeAll { $0.id == one.id } }
                if deed == .run { started[one.id] = one.changedAt }
            } catch is CancellationError {
            } catch { failure = error.localizedDescription }
        }
        guard visit == self.visit else { return nil }
        // If it failed, someone else may have been faster.
        await read(project: one.projectID, anew: true)
        if visit == self.visit { waiting[one.id] = waiting[one.id].flatMap { $0 > 1 ? $0 - 1 : nil } }
        return failure
    }

    func text(of one: Automation) async throws -> AutomationText? {
        try await ask(AutomationCall.text(of: one)) { try PluginAnswer.result(AutomationText.self, $0) }
    }

    func runs(of one: Automation, after cursor: String? = nil) async throws -> AutomationRuns? {
        try await ask(AutomationCall.runs(of: one, after: cursor)) {
            try PluginAnswer.result(AutomationRuns.self, $0)
        }
    }

    // MARK: - What the server answers

    private struct Next: Sendable {
        /// Nil from a plugin that doesn't say their projects.
        var items: [Item]?
        var hasMore = false
        /// bb-decisions couldn't read them this time.
        var isUnread = false
    }

    nonisolated private static func upNext(_ data: Data) throws -> Next {
        struct Row: Decodable {
            let item: Item
            let hasProject: Bool

            enum Key: String, CodingKey { case id, name, at, threadId, projectName }

            init(from decoder: any Decoder) throws {
                let values = try decoder.container(keyedBy: Key.self)
                let time = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
                hasProject = values.contains(.projectName)
                item = Item(
                    id: try values.decode(String.self, forKey: .id),
                    name: try values.decode(String.self, forKey: .name),
                    date: try Date(values.decode(String.self, forKey: .at), strategy: time),
                    threadID: try values.decodeIfPresent(String.self, forKey: .threadId),
                    projectName: try values.decodeIfPresent(String.self, forKey: .projectName) ?? "")
            }
        }
        struct Answer: Decodable {
            struct Omitted: Decodable { let automations: Int? }
            let automations: [Row]?
            let omitted: Omitted?
        }
        let answer = try PluginAnswer.result(Answer.self, data)
        guard let rows = answer.automations else { return Next(isUnread: true) }
        guard rows.allSatisfy(\.hasProject) else { return Next() }
        return Next(items: rows.map(\.item), hasMore: (answer.omitted?.automations ?? 0) > 0)
    }

    private struct Overview: Decodable {
        struct Row: Decodable {
            let automation: Automation
            let project: Project
        }
        struct Project: Decodable { let name: String }
        let automations: [Row]
    }

    nonisolated private static func overview(_ data: Data) throws -> ([Automation], [String: String]) {
        let rows = try PluginAnswer.result(Overview.self, data).automations
        let now = Date.now
        return (
            rows.map(\.automation).filter { !$0.isOver(at: now) },
            Dictionary(rows.map { ($0.automation.projectID, $0.project.name) }) { first, _ in first }
        )
    }

    nonisolated private static func list(_ data: Data) throws -> [Automation] {
        let now = Date.now
        return try PluginAnswer.result([Automation].self, data).filter { !$0.isOver(at: now) }
    }

    nonisolated static func items(_ data: Data) throws -> [Item] {
        let (all, names) = try overview(data)
        return items(all, names)
    }

    nonisolated private static func items(_ all: [Automation], _ names: [String: String]) -> [Item] {
        all.compactMap { one in
            guard one.isOn, one.problem == nil, !one.isScript, let next = one.next else { return nil }
            return Item(
                id: one.id, name: one.name, date: next, threadID: one.threadID,
                projectName: names[one.projectID] ?? "")
        }
        .sorted { ($0.date, $0.id) < ($1.date, $1.id) }
    }
}
