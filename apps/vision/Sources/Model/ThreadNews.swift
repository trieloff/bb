import Foundation
import Observation

/// What rows say of a thread that bb's list of them doesn't have: what it does
/// right now, how its answer begins, when it's due again and when it may notify.
/// Each row asks for its own while it's in view.
@MainActor
@Observable
final class ThreadNews {
    /// Empty for a thread there's nothing to say of yet.
    private(set) var steps: [String: String] = [:]
    /// How many messages wait in a thread.
    private(set) var queues: [String: Int] = [:]
    /// What changed in a thread's folders.
    private(set) var changes: [String: ThreadFacts.Changes] = [:]
    /// What automations have ahead for a thread, the next one first.
    private(set) var appointments: [String: [Appointment]] = [:]
    /// What automations are called, by their IDs.
    private(set) var automations: [String: String] = [:]
    /// Empty for a server without the plugin that notifies.
    private(set) var levels: [String: Loudness] = [:]
    private(set) var canSetLevels = false
    /// How much the threads at work did since the person read them.
    private(set) var sinceRead: [String: SinceRead] = [:]
    /// Whether the server counts that; nil until it was asked.
    private(set) var countsSinceRead: Bool?
    private var answers: [String: Answer] = [:]

    /// The next time an automation writes to a thread.
    struct Appointment: Equatable, Identifiable, Sendable {
        let id, name: String
        let date: Date
    }

    private struct Answer {
        let date: Date
        let text: String
    }

    @ObservationIgnored private var session: ServerSession?
    @ObservationIgnored private var engine: TimelineEngine?
    @ObservationIgnored private var isPreparing = false
    /// As of when the changes in a thread's folders were asked for.
    @ObservationIgnored private var changesAsked: [String: Date] = [:]

    func attach(_ session: ServerSession?) {
        self.session = session
        steps = [:]
        queues = [:]
        changes = [:]
        changesAsked = [:]
        appointments = [:]
        automations = [:]
        levels = [:]
        canSetLevels = false
        sinceRead = [:]
        countsSinceRead = nil
        answers = [:]
    }

    // MARK: - What it does

    /// Keeps up with what a thread does for as long as the row's task lasts.
    func followStep(of threadID: String) async {
        while !Task.isCancelled {
            let size = await readStep(of: threadID)
            // A long turn makes a long answer, which is worth asking for less often.
            try? await Task.sleep(for: .seconds(min(120, max(8, size / 12_000))))
        }
    }

    private func readStep(of threadID: String) async -> Int {
        guard let session else { return 0 }
        let call = ThreadBoard.Request(
            method: "GET", path: "threads/\(threadID)/timeline",
            query: [
                URLQueryItem(name: "segmentLimit", value: "1"),
                URLQueryItem(name: "deferContent", value: "true"),
            ])
        guard let data = try? await ThreadBoard.send(call, session) else {
            // The room kept for it goes.
            if !Task.isCancelled, steps[threadID] == nil { steps[threadID] = "" }
            return 0
        }
        do {
            let engine = try engineOrNew()
            let json = String(decoding: data, as: UTF8.self)
            let step = try await engine.step(json) ?? ""
            guard session === self.session, !Task.isCancelled else { return data.count }
            if step != steps[threadID] { steps[threadID] = step }
        } catch {
            // The row says the rest without it.
        }
        return data.count
    }

    private func engineOrNew() throws -> TimelineEngine {
        let engine = try engine ?? TimelineEngine()
        self.engine = engine
        return engine
    }

    // MARK: - What waits to be sent

    /// Keeps up with a thread's queue for as long as the row's task lasts.
    func followQueue(of threadID: String) async {
        while !Task.isCancelled {
            await readQueue(of: threadID)
            try? await Task.sleep(for: .seconds(15))
        }
    }

    private func readQueue(of threadID: String) async {
        guard let session,
            let data = try? await ThreadBoard.send(
                .init(method: "GET", path: "threads/\(threadID)/queued-messages"), session),
            let queue = try? await engineOrNew()
                .queue(String(decoding: data, as: UTF8.self), status: "idle"),
            session === self.session, !Task.isCancelled
        else { return }
        if queues[threadID] != queue.count { queues[threadID] = queue.count }
    }

    // MARK: - How much it did

    /// Keeps up with how much these did for as long as the task lasts.
    func followSinceRead(of threadIDs: [String]) async {
        while !Task.isCancelled, !threadIDs.isEmpty, countsSinceRead != false {
            await readSinceRead(of: threadIDs)
            try? await Task.sleep(for: .seconds(30))
        }
    }

    private struct Threads: Encodable { let threadIds: [String] }
    private struct Counted: Decodable { let threads: [SinceRead] }
    /// How many the plugin takes at a time.
    private static let mostCounted = 60

    private func readSinceRead(of threadIDs: [String]) async {
        guard let session else { return }
        do {
            var read: [SinceRead] = []
            for first in stride(from: 0, to: threadIDs.count, by: Self.mostCounted) {
                let ids = Threads(threadIds: Array(threadIDs[first...].prefix(Self.mostCounted)))
                let data = try await ThreadBoard.send(ThreadBoard.rpc("listSinceRead", ids), session)
                read += try PluginAnswer.result(Counted.self, data).threads
            }
            guard session === self.session, !Task.isCancelled else { return }
            countsSinceRead = true
            let all = sinceRead.merging(read.map { ($0.threadId, $0) }) { _, new in new }
            if all != sinceRead { sinceRead = all }
        } catch {
            guard session === self.session, (error as? ThreadBoard.RequestFailure)?.isMissing == true
            else { return }
            // An older plugin, or none.
            countsSinceRead = false
        }
    }

    // MARK: - What it changed

    /// Reads it again only once a thread has had news since, or began or stopped to work.
    func readChanges(of threads: [ThreadSummary]) async {
        guard let session else { return }
        let due = threads.filter {
            !$0.environmentIDs.isEmpty && changesAsked[$0.id] != max($0.attentionAt, $0.since)
        }
        guard !due.isEmpty else { return }
        for thread in due { changesAsked[thread.id] = max(thread.attentionAt, thread.since) }
        guard
            let folders = try? await ThreadFacts.folders(
                Array(Set(due.flatMap(\.environmentIDs))), session)
        else {
            for thread in due { changesAsked[thread.id] = nil }
            return
        }
        guard session === self.session else { return }
        for thread in due {
            if let all = ThreadFacts.Changes(thread.environmentIDs.compactMap { folders[$0] }) {
                learn(all, of: thread)
            }
        }
    }

    func learn(_ changes: ThreadFacts.Changes, of thread: ThreadSummary) {
        if self.changes[thread.id] != changes { self.changes[thread.id] = changes }
    }

    // MARK: - What it answered

    /// How the thread's last answer begins; empty if it said nothing, and nil
    /// while that isn't known.
    func answer(of thread: ThreadSummary) -> String? {
        // The one from before is closer to it than nothing.
        answers[thread.id]?.text
    }

    func readAnswer(of thread: ThreadSummary) async {
        guard let session, answers[thread.id]?.date != thread.attentionAt else { return }
        struct Output: Decodable { let output: String? }
        let call = ThreadBoard.Request(method: "GET", path: "threads/\(thread.id)/output")
        guard let data = try? await ThreadBoard.send(call, session) else { return }
        let text = await Task.detached {
            let output = try? JSONDecoder().decode(Output.self, from: data).output
            return Excerpt.lines(of: output ?? "")
        }.value
        guard session === self.session else { return }
        answers[thread.id] = Answer(date: thread.attentionAt, text: text)
    }

    // MARK: - When it's due

    func readAppointments(of threadID: String) async {
        guard let session else { return }
        let call = ThreadBoard.Request(
            method: "POST", path: "plugins/automations/rpc/automations_list",
            body: try? JSONEncoder().encode(["targetThreadId": threadID]))
        guard let data = try? await ThreadBoard.send(call, session),
            session === self.session
        else { return }
        let names = automations.merging((try? Self.names(data)) ?? [:]) { _, new in new }
        if automations != names { automations = names }
        let next = (try? Self.appointments(data, after: .now)) ?? []
        if appointments[threadID] != next { appointments[threadID] = next }
    }

    /// One that couldn't be read has less.
    private struct Automation: Decodable {
        let id: String
        let name: String?
        let enabled: Bool?
        let nextRunAt: Double?
    }

    nonisolated static func names(_ data: Data) throws -> [String: String] {
        try PluginAnswer.result([Automation].self, data)
            .reduce(into: [:]) { names, row in names[row.id] = row.name?.nonEmpty }
    }

    nonisolated static func appointments(_ data: Data, after now: Date) throws -> [Appointment] {
        try PluginAnswer.result([Automation].self, data)
            .filter { $0.enabled == true }
            .compactMap { row in
                row.nextRunAt.map {
                    Appointment(id: row.id, name: row.name ?? "", date: Date(milliseconds: $0))
                }
            }
            .filter { $0.date > now }
            .sorted { ($0.date, $0.id) < ($1.date, $1.id) }
    }

    // MARK: - Before anyone looks

    /// How many rows somebody sees without scrolling far.
    private static let first = 24

    /// Reads what the first rows of a list will say, for them to have it from the start.
    func prepare(_ lists: ThreadLists) async {
        guard !isPreparing else { return }
        isPreparing = true
        defer { isPreparing = false }
        let rows = (lists.pinned + lists.unread + lists.working).prefix(Self.first)
        var reads: [@MainActor () async -> Void] = [
            { await self.readChanges(of: rows.map(\.thread)) }
        ]
        for thread in rows.map({ $0.isUnread ? $0.speaker : $0.thread })
        where answers[thread.id]?.date != thread.attentionAt {
            reads.append { await self.readAnswer(of: thread) }
        }
        for id in rows.map(\.id) where appointments[id] == nil {
            reads.append { await self.readAppointments(of: id) }
        }
        let workers = (lists.pinned + lists.working).filter(\.isWorking).map(\.worker.id)
        if countsSinceRead != false, workers.contains(where: { sinceRead[$0] == nil }) {
            reads.append { await self.readSinceRead(of: workers) }
        }
        await withTaskGroup(of: Void.self) { group in
            var next = reads.makeIterator()
            func add() { if let read = next.next() { group.addTask { await read() } } }
            for _ in 0..<4 { add() }
            for await _ in group { add() }
        }
    }

    // MARK: - When it may notify

    func readLevels(of threadIDs: [String]) async {
        guard let session else { return }
        var all: [String: Loudness] = [:]
        for start in stride(from: 0, to: threadIDs.count, by: 200) {
            let some = Array(threadIDs[start..<min(start + 200, threadIDs.count)])
            guard let data = try? await ThreadBoard.send(Loudness.reading(some), session),
                let levels = try? Loudness.levels(data)
            else { return }
            all.merge(levels) { first, _ in first }
        }
        guard session === self.session, !Task.isCancelled else { return }
        canSetLevels = true
        if all != levels { levels = all }
    }

    /// Nil if it's not the same for all of them.
    func level(of threadIDs: [String]) -> Loudness? {
        let levels = Set(threadIDs.map { self.levels[$0] ?? .inherit })
        return levels.count == 1 ? levels.first : nil
    }

    /// Why it didn't work, if it didn't.
    func setLevel(_ level: Loudness, of threadIDs: [String]) async -> String? {
        guard let session else { return nil }
        let before = levels
        for id in threadIDs { levels[id] = level }
        do {
            for id in threadIDs { _ = try await ThreadBoard.send(level.setting(id), session) }
            return nil
        } catch {
            levels = before
            return error.localizedDescription
        }
    }
}

/// The beginning of a message, as plain words for a line or two.
enum Excerpt {
    private static let longest = 280

    static func lines(of markdown: String) -> String {
        var words: [String] = []
        var length = 0
        var isCode = false
        // Only of use where nothing follows it.
        var heading: String?
        for line in markdown.split(whereSeparator: \.isNewline) {
            let line = line.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("```") || line.hasPrefix("~~~") {
                isCode.toggle()
                continue
            }
            // Tables and rules say nothing without their form.
            guard !isCode, !line.hasPrefix("|"), line.contains(where: \.isLetter) else { continue }
            let text = plain(line)
            guard !text.isEmpty else { continue }
            if line.hasPrefix("#") {
                heading = heading ?? text
                continue
            }
            words.append(text)
            length += text.count
            if length > longest { break }
        }
        return words.isEmpty
            ? heading ?? "" : String(words.joined(separator: " ").prefix(longest))
    }

    private static func plain(_ line: String) -> String {
        let text = line.replacing(/^(#{1,6}\s+|>\s*|[-*+]\s+(\[[ xX]\]\s+)?|\d+[.)]\s+)+/, with: "")
        let options = AttributedString.MarkdownParsingOptions(
            allowsExtendedAttributes: false, interpretedSyntax: .inlineOnly)
        guard let styled = try? AttributedString(markdown: text, options: options) else {
            return text
        }
        return String(styled.characters)
    }
}
