import Foundation

/// What a link with the key does at the server, without asking the person.
enum LinkAct: Equatable, Sendable {
    case send(String, threadID: String)
    case begin(String, projectID: String)
    case settle(threadID: String)
    case snooze(threadID: String, until: Date)
    case answer(Reply)
    /// What the agent said last, and whether it's at work.
    case read(threadID: String)
    /// All that waits for the person.
    case waiting

    /// An answer to one thing that waits.
    struct Reply: Equatable, Sendable {
        /// Needed if several things wait in the thread.
        var entryID: String?
        var threadID: String?
        /// Options by their value or their words.
        var choices: [String] = []
        var text: String?
    }

    struct Refusal: Error, LocalizedError {
        let errorDescription: String?
        init(_ reason: String) { errorDescription = reason }
    }

    typealias Send = @MainActor (ThreadBoard.Request) async throws -> Data

    /// Whether the other app gets to read what's in threads, which no website may.
    var tellsWords: Bool {
        switch self {
        case .read, .waiting: true
        case .send, .begin, .settle, .snooze, .answer: false
        }
    }

    /// Does it, and answers what the other app is told.
    @MainActor
    func perform(
        _ send: Send, settings: UserDefaults = NewThreadChoices.home()
    ) async throws -> [URLQueryItem] {
        switch self {
        case .send(let text, let id):
            _ = try await send(ThreadBoard.request(.send(text), threadID: id))
            return Self.thread(id)
        case .begin(let text, let project):
            struct Begun: Decodable { let id: String }
            let terms = await NewThreadChoices(in: settings).terms(in: project) {
                try await send(.init(method: "GET", path: $0, query: $1))
            }
            let body = SharingDesk.opening([["type": "text", "text": text]], in: project, on: terms)
            let answer = try await send(
                .init(method: "POST", path: "threads", body: try JSONSerialization.data(withJSONObject: body)))
            return Self.thread(try JSONDecoder().decode(Begun.self, from: answer).id)
        case .settle(let id):
            _ = try await send(ThreadBoard.request(.archive, threadID: id))
            return Self.thread(id)
        case .snooze(let id, let date):
            let answer = try await send(ThreadBoard.request(.snooze(until: date), threadID: id))
            if let reason = DecisionsAnswer.refusal(answer) { throw Refusal(reason) }
            return Self.thread(id)
        case .answer(let reply):
            let entry = try reply.entry(
                in: try await Self.entries(send, withElsewhere: reply.entryID != nil))
            guard let answer = reply.answer(to: entry) else { throw Refusal("That’s not one of the answers.") }
            let data = try await send(ThreadBoard.rpc("answerQueue", answer))
            let receipt = try PluginAnswer.result(AttentionReceipt.self, data)
            guard receipt.ok else { throw Refusal(receipt.reason ?? "The server refused it.") }
            return Self.thread(entry.threadID)
        case .read(let id):
            struct Output: Decodable { let output: String? }
            struct State: Decodable { let status: String }
            // In this order, an agent that's done by now has said its last.
            let state = try await send(.init(method: "GET", path: "threads/\(id)"))
            let output = try await send(.init(method: "GET", path: "threads/\(id)/output"))
            return Self.thread(id) + [
                .init(name: "status", value: try JSONDecoder().decode(State.self, from: state).status),
                .init(name: "text", value: try JSONDecoder().decode(Output.self, from: output).output ?? ""),
            ]
        case .waiting:
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
            let items = try encoder.encode(try await Self.entries(send).map(Item.init))
            return [.init(name: "items", value: String(decoding: items, as: UTF8.self))]
        }
    }

    private static func thread(_ id: String) -> [URLQueryItem] { [.init(name: "thread", value: id)] }

    @MainActor
    private static func entries(_ send: Send, withElsewhere: Bool = false) async throws -> [Attention.Entry] {
        let all = try PluginAnswer.result(Attention.self, try await send(ThreadBoard.rpc("listQueue")))
        return all.stops.flatMap(\.entries) + (withElsewhere ? all.elsewhere : [])
    }

    /// Something that waits, as the other app reads it.
    struct Item: Encodable, Equatable {
        struct Choice: Encodable, Equatable { let value, label: String }
        let entry, thread, kind, title, text: String
        let choices: [Choice]
        let takesSeveral, takesText: Bool

        init(_ entry: Attention.Entry) {
            self.entry = entry.id
            thread = entry.threadID
            kind = entry.kind.rawValue
            title = entry.title
            text = entry.text
            choices = Reply.choices(of: entry).map { Choice(value: $0.value, label: $0.label) }
            takesSeveral = entry.multiSelect && !choices.isEmpty
            takesText = Reply.takesText(entry)
        }
    }
}

extension LinkAct.Reply {
    /// The thing it's for. Never guesses between several.
    func entry(in entries: [Attention.Entry]) throws -> Attention.Entry {
        let found = entries.filter {
            (entryID == nil || $0.id == entryID) && (threadID == nil || $0.threadID == threadID)
        }
        guard let first = found.first else { throw LinkAct.Refusal("It doesn’t wait any more.") }
        guard found.count == 1 else {
            throw LinkAct.Refusal("Several things wait there. Say which one with “entry”.")
        }
        return first
    }

    typealias Choice = (value: String, label: String, answer: AttentionAnswer)

    /// What one word answers. Several questions at once need the app, as does a key or password.
    static func choices(of entry: Attention.Entry) -> [Choice] {
        guard entry.isAnswerable, (entry.questions?.count ?? 0) < 2 else { return [] }
        if entry.kind == .question, entry.multiSelect {
            return entry.options.map { ($0.value, $0.label, entry.pick([$0.value])) }
        }
        return entry.choices.compactMap { choice in
            guard case .answer(let answer) = choice.effect else { return nil }
            return (choice.id, choice.title, answer)
        }
    }

    /// Whether one's own words are an answer, as in the app: in a field, or in the form of a
    /// question with several answers.
    static func takesText(_ entry: Attention.Entry) -> Bool {
        entry.replyAction != nil || entry.allowsText && entry.form?.count == 1
    }

    /// Nil if it's none that the thing takes.
    func answer(to entry: Attention.Entry) -> AttentionAnswer? {
        guard !choices.isEmpty else {
            guard let text, Self.takesText(entry) else { return nil }
            return entry.kind == .question ? entry.pick([], text: text) : entry.reply(text)
        }
        let known = Self.choices(of: entry)
        let chosen = choices.compactMap { word in
            known.first { $0.value == word } ?? known.first { $0.label.lowercased() == word.lowercased() }
        }
        guard chosen.count == choices.count, chosen.count == 1 || entry.multiSelect else { return nil }
        if entry.kind == .question {
            guard text == nil || Self.takesText(entry) else { return nil }
            return entry.pick(chosen.map(\.value), text: text)
        }
        return text == nil ? chosen[0].answer : nil
    }
}
