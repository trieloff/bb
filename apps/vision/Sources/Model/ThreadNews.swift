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
    /// What runs for a thread in the background.
    private(set) var work: [String: [ActiveWork]] = [:]
    /// What somebody just stopped, until it's over.
    private(set) var stopping: Set<String> = []
    /// Why that didn't work, by thread.
    private(set) var stopFailures: [String: String] = [:]
    /// The messages that wait in a thread.
    private(set) var queues: [String: Pending] = [:]
    /// What automations have ahead for a thread, the next one first.
    private(set) var appointments: [String: [Appointment]] = [:]
    /// Empty for a server without the plugin that notifies.
    private(set) var levels: [String: Loudness] = [:]
    private(set) var canSetLevels = false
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

    func attach(_ session: ServerSession?) {
        self.session = session
        steps = [:]
        work = [:]
        stopping = []
        stopFailures = [:]
        queues = [:]
        appointments = [:]
        levels = [:]
        canSetLevels = false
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
            let work = try await engine.work(json)
            guard session === self.session, !Task.isCancelled else { return data.count }
            if step != steps[threadID] { steps[threadID] = step }
            if work != self.work[threadID] {
                self.work[threadID] = work
                let running = Set(self.work.values.joined().flatMap(\.items).compactMap(\.stopId))
                stopping.formIntersection(running)
            }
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

    func stop(_ job: String, of threadID: String) async {
        guard let session else { return }
        stopping.insert(job)
        stopFailures[threadID] = nil
        do {
            _ = try await ThreadBoard.send(
                .init(method: "POST", path: "threads/\(threadID)/background-tasks/\(job)/stop"),
                session)
            _ = await readStep(of: threadID)
        } catch {
            stopping.remove(job)
            stopFailures[threadID] = error.localizedDescription
        }
    }

    // MARK: - What waits to be sent

    /// Keeps up with a thread's queue for as long as the row's task lasts.
    func followQueue(of thread: ThreadSummary) async {
        guard let session else { return }
        let pending = queues[thread.id] ?? Pending(threadID: thread.id, session: session)
        queues[thread.id] = pending
        let status = thread.state == .running ? "active" : "idle"
        pending.reload = { [weak self, weak pending] in
            guard let self, let pending, let engine = try? engineOrNew() else { return }
            await pending.show(
                pending.fetch(), status: status, displayStatus: status, with: engine)
        }
        while !Task.isCancelled {
            await pending.reload?()
            try? await Task.sleep(for: .seconds(15))
        }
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
        let next = (try? Self.appointments(data, after: .now)) ?? []
        if appointments[threadID] != next { appointments[threadID] = next }
    }

    nonisolated static func appointments(_ data: Data, after now: Date) throws -> [Appointment] {
        // One that couldn't be read has less.
        struct Row: Decodable {
            let id: String
            let name: String?
            let enabled: Bool?
            let nextRunAt: Double?
        }
        return try PluginAnswer.result([Row].self, data)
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
        var reads: [@MainActor () async -> Void] = []
        for thread in rows.filter(\.isUnread).map(\.speaker)
        where answers[thread.id]?.date != thread.attentionAt {
            reads.append { await self.readAnswer(of: thread) }
        }
        for id in rows.map(\.id) where appointments[id] == nil {
            reads.append { await self.readAppointments(of: id) }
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
