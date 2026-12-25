import SwiftUI

/// Where the person is in the Inbox, and what they began there. All parts of a
/// window that show it share one.
@MainActor
@Observable
final class InboxFocus {
    typealias Stop = Attention.Stop
    typealias Entry = Attention.Entry

    /// All there is to go through, in order.
    private(set) var stops: [Stop] = []
    /// The one in front, which stays for a moment once it's answered.
    private(set) var shown: Stop?
    private(set) var selection: Stop.ID?
    /// What was ticked off, and is still there to see.
    private(set) var ticks: [Tick] = []
    /// Answers begun, by entry: they wait while the person looks at others.
    private var drafts: [Entry.ID: InboxDraft] = [:]

    var sheet: InboxSheet?
    /// What a thread's action asks first.
    var prompt: ThreadPrompt?
    /// Whose card to take away, once the person has said so.
    var clearing: Attention.Entry?
    /// Whether the keyboard takes room and the arrows.
    var isWriting = false
    /// Whether the answers lie on the flat half of a folded iPhone Duo.
    var isOnDesk = false

    /// Whether what a thread waits for unfolds above its message box, where the
    /// thread stands beside a list. Elsewhere there are cards for it.
    var unfolds = false { didSet { if unfolds != oldValue { unfoldShown() } } }
    /// Whether the Inbox itself shows, in which everything starts unfolded.
    var isInFront = false { didSet { if isInFront != oldValue { unfoldShown() } } }
    /// Whether its list does, which says what was answered.
    var hasList = false
    /// What is unfolded, and in which thread.
    private(set) var unfolded: (threadID: String, entryID: Entry.ID)?
    /// What the agents in threads stopped for and was answered here, by the
    /// name the thread has for it.
    private(set) var given: Set<String> = []

    @ObservationIgnored private var attention: Attention?
    @ObservationIgnored private var first: String?
    @ObservationIgnored private var fading: Task<Void, Never>?
    /// How long what's done stays in view.
    @ObservationIgnored var pause = Duration.seconds(0.45)
    @ObservationIgnored var tickTime = Duration.seconds(6)

    struct Tick: Equatable, Identifiable {
        let entry: Entry
        /// Until then the answer is only on its way.
        fileprivate(set) var hasLeft = false
        var id: Entry.ID { entry.id }
    }

    // MARK: - What waits

    /// Takes in what waits now, with what belongs to `first` in front.
    func follow(_ attention: Attention?, first: String?) {
        self.attention = attention
        self.first = first
        let waiting = Set((attention?.entries ?? []).map(\.id))
        // One that comes back was taken back.
        ticks.removeAll { $0.hasLeft && waiting.contains($0.id) }
        for index in ticks.indices where !waiting.contains(ticks[index].id) {
            ticks[index].hasLeft = true
        }
        arrange()
    }

    private func arrange() {
        var all = attention ?? Attention()
        let waiting = Set(all.entries.map(\.id))
        all.entries += ticks.map(\.entry).filter { !waiting.contains($0.id) }
        let before = stops.map(\.id)
        stops = first.map { all.stops(first: $0) } ?? all.stops
        let next = Attention.successor(of: selection, in: stops, before: before)
        guard let old = selection, shown != nil, next != old else {
            selection = next
            return show()
        }
        // Another one's answers shouldn't be where a finger still is.
        Task {
            try? await Task.sleep(for: pause)
            guard selection == old, !isWaiting(old) else { return }
            selection = stops.contains { $0.id == next } ? next : stops.first?.id
            show()
        }
    }

    private func show() {
        let next = stops.first { $0.id == selection }
        // Without fading: one that stops halfway would leave the old card there.
        guard next != shown else { return }
        let isAnother = next?.id != shown?.id
        shown = next
        if isAnother { unfoldShown() }
    }

    func isWaiting(_ id: Stop.ID) -> Bool { stops.contains { $0.id == id } }

    // MARK: - Going through it

    func go(to id: Stop.ID?) {
        guard let id, isWaiting(id) else { return }
        if id == selection { return unfoldShown() }
        selection = id
        isWriting = false
        show()
    }

    /// Where the one in front is, from 1.
    var place: Int? { stops.firstIndex { $0.id == shown?.id }.map { $0 + 1 } }

    func neighbour(_ steps: Int) -> Stop? {
        guard let index = stops.firstIndex(where: { $0.id == selection }),
            stops.indices.contains(index + steps)
        else { return nil }
        return stops[index + steps]
    }

    func move(by steps: Int) { go(to: neighbour(steps)?.id) }

    /// Goes to what a thread waits with, or to one entry of it.
    func reveal(_ entry: Entry.ID?, of threadID: String) {
        let stop =
            stops.first { $0.entries.contains { $0.id == entry } }
            ?? stops.first { $0.entries.contains { $0.belongs(to: threadID) } }
        go(to: stop?.id)
    }

    /// What else the same coordinator wants, and where it is in the pile.
    func others(of stop: Stop) -> [(entry: Entry, stop: Stop)] {
        guard case .one(let entry) = stop else { return [] }
        let owner = entry.coordinator?.threadID ?? entry.threadID
        return stops.filter { $0.id != stop.id }.flatMap { other in
            other.entries.filter { $0.belongs(to: owner) }.map { ($0, other) }
        }
    }

    // MARK: - In a thread

    func unfold(_ id: Entry.ID, in threadID: String) { unfolded = (threadID, id) }
    func fold() { unfolded = nil }

    private func unfoldShown() {
        guard unfolds, isInFront, case .one(let entry) = shown else { return fold() }
        unfold(entry.id, in: entry.threadID)
    }

    /// The one to show in a thread, of those that wait in it. One that was just
    /// answered stays until the next one comes.
    func front(of entries: [Entry]) -> Entry? {
        if let entry = entries.first(where: { $0.id == unfolded?.entryID }) { return entry }
        if isInFront, case .one(let entry) = shown, entry.threadID == unfolded?.threadID {
            return entry
        }
        return entries.first
    }

    /// Goes on to another of the same thread's. The list goes along, unless that
    /// would show another thread.
    func turn(to entry: Entry, in threadID: String) {
        unfold(entry.id, in: threadID)
        if isInFront, entry.threadID == threadID { go(to: entry.id) }
    }

    // MARK: - Answering

    func draft(of entry: Entry) -> InboxDraft { drafts[entry.id] ?? InboxDraft() }

    func change(_ entry: Entry, _ change: (inout InboxDraft) -> Void) {
        change(&drafts[entry.id, default: InboxDraft()])
    }

    /// The words written about an entry, beginning with a suggestion if there is
    /// one.
    func words(for entry: Entry) -> Binding<String> {
        Binding {
            self.draft(of: entry).text ?? entry.suggestedWords ?? ""
        } set: { text in
            self.change(entry) { $0.text = text }
        }
    }

    func give(
        _ answer: AttentionAnswer, to entry: Entry, saying receipt: String, on board: ThreadBoard
    ) {
        isWriting = false
        if case .interaction(let id) = entry.source { given.insert(id) }
        Task { await board.answer(answer, to: entry, saying: receipt) }
    }

    /// Puts an entry off. One on a card goes alone, and the rest of its thread stays.
    /// Otherwise it's about the thread, or that was asked for.
    func putOff(
        _ entry: Entry, until date: Date, withThread: Bool = false, on board: ThreadBoard
    ) {
        if entry.isOnCard, !withThread {
            give(
                entry.putOff(until: date), to: entry, saying: "Back \(date.comeback())", on: board)
        } else if let thread = board.thread(entry.threadID) {
            Task { await board.perform(.snooze(until: date), on: thread) }
        }
    }

    func bringBack(_ entry: Entry, on board: ThreadBoard) async {
        guard case .card(let itemID) = entry.source else { return }
        let item = DecisionInbox.Card.Item(id: itemID, kind: .loose, text: entry.text, state: .open)
        await board.decide(.act(.now, on: item, of: entry.threadID))
    }

    /// Ticks off something only the person can do. It stays in view for a moment,
    /// with a way back.
    func tick(_ entry: Entry, on board: ThreadBoard) {
        guard !ticks.contains(where: { $0.id == entry.id }) else { return }
        ticks.append(Tick(entry: entry))
        give(entry.act(.done), to: entry, saying: "Done", on: board)
        fade()
    }

    /// Takes the tick off again, also once the answer has gone out.
    func untick(_ entry: Entry, on board: ThreadBoard) {
        if board.desk.undoable?.entryID == entry.id {
            Task { await board.desk.undo() }
        } else if case .card(let itemID) = entry.source {
            Task {
                let item = DecisionInbox.Card.Item(
                    id: itemID, kind: .loose, text: entry.text, state: .done)
                if await board.decide(.act(.reopen, on: item, of: entry.threadID)) {
                    ticks.removeAll { $0.id == entry.id }
                    arrange()
                }
            }
        }
    }

    /// Takes what's ticked off out of view.
    func clearTicks() {
        fading?.cancel()
        withAnimation {
            ticks.removeAll()
            arrange()
        }
    }

    /// Each tick starts the time anew, so that rows don't move under a finger.
    private func fade() {
        fading?.cancel()
        fading = Task { [weak self, tickTime] in
            try? await Task.sleep(for: tickTime)
            if !Task.isCancelled { self?.clearTicks() }
        }
    }
}

/// What has too much to it for a card.
enum InboxSheet: Identifiable {
    case pictures(Attention.Entry, Int)
    case plan(Attention.Entry)
    case secret(Attention.Entry)
    /// When it comes back, or its thread.
    case time(Attention.Entry, withThread: Bool)
    /// What was put off.
    case later
    case command(Attention.Entry)

    var id: String {
        switch self {
        case .pictures(let entry, _): "pictures/\(entry.id)"
        case .plan(let entry): "plan/\(entry.id)"
        case .secret(let entry): "secret/\(entry.id)"
        case .time(let entry, _): "time/\(entry.id)"
        case .later: "later"
        case .command(let entry): "command/\(entry.id)"
        }
    }
}

/// An answer the person has begun. Nothing secret is ever in here.
struct InboxDraft: Equatable {
    typealias Question = Attention.Entry.Question
    typealias Reply = AttentionAnswer.Reply

    /// Nil until something was written.
    var text: String?
    /// The answers to several questions, by the question's id.
    var replies: [String: Reply] = [:]
    /// The questions the person is through with.
    var finished: Set<String> = []
    /// One they went back to.
    var reopened: String?
    /// Wishes about the steps of a plan, by the step's place.
    var wishes: [Int: String] = [:]

    /// The question to answer next; nil once all are through.
    func front(of questions: [Question]) -> Question? {
        questions.first { $0.id == reopened } ?? questions.first { !finished.contains($0.id) }
    }

    func reply(to question: Question) -> Reply { replies[question.id] ?? Reply() }

    /// One tap answers a question with one answer. Of several, the person says
    /// themselves when that's all.
    mutating func pick(_ value: String, for question: Question) {
        var reply = reply(to: question)
        if question.multiSelect {
            if let index = reply.selected.firstIndex(of: value) {
                reply.selected.remove(at: index)
            } else {
                reply.selected.append(value)
            }
            replies[question.id] = reply
        } else {
            replies[question.id] = Reply(selected: [value])
            finish(question)
        }
    }

    mutating func write(_ text: String, for question: Question) {
        var reply = reply(to: question)
        reply.freeText = text.isEmpty ? nil : text
        // Words of one's own are the answer where there can only be one.
        if !question.multiSelect, !text.isEmpty { reply.selected = [] }
        replies[question.id] = reply
    }

    mutating func finish(_ question: Question) {
        finished.insert(question.id)
        reopened = nil
    }

    func canFinish(_ question: Question) -> Bool {
        question.isRequired == false || !trimmed(question).isEmpty
    }

    private func trimmed(_ question: Question) -> Reply {
        var reply = reply(to: question)
        reply.freeText = reply.freeText?.trimmed
        return reply
    }

    /// What goes out. The server takes no empty answers.
    func answers(to questions: [Question]) -> [String: Reply] {
        questions.reduce(into: [:]) { answers, question in
            let reply = trimmed(question)
            if !reply.isEmpty { answers[question.id] = reply }
        }
    }
}

extension Attention.Entry {
    /// The questions to go through one by one; nil where a tap answers it all.
    var form: [Question]? {
        guard kind == .question, isAnswerable else { return nil }
        if let questions, questions.count > 1 { return questions }
        guard multiSelect else { return nil }
        return [
            Question(
                id: questions?.first?.id ?? "only", prompt: text, multiSelect: true,
                allowFreeText: allowsText, options: options)
        ]
    }

    /// What becomes of the person's own words; nil where they aren't an answer.
    var replyAction: AttentionAnswer.Action? {
        // An older server lists its one question as well.
        kind == .question ? (isAnswerable && allowsText && form == nil ? .answer : nil) : writtenAction
    }

    var replyPrompt: String {
        switch kind {
        case .plan: "What should change?"
        case .stuck, .failed, .ready: "Write to \(name)…"
        default: options.isEmpty ? "Your answer…" : "Reply…"
        }
    }

    /// What to ask one that's stuck, for the person to change.
    var suggestedWords: String? {
        guard kind == .stuck, case .answer(let answer) = mainChoice?.effect else { return nil }
        return answer.text
    }

    func reply(_ words: String) -> AttentionAnswer? {
        guard let replyAction, let words = words.trimmed else { return nil }
        return replyAction == .answer ? pick([], text: words) : act(replyAction, text: words)
    }

    /// Answers to `form`.
    func answer(_ replies: [String: AttentionAnswer.Reply]) -> AttentionAnswer {
        if let questions, questions.count > 1 {
            return AttentionAnswer(entryID: id, action: .answer, replies: replies)
        }
        let reply = replies.values.first ?? .init()
        return pick(reply.selected, text: reply.freeText)
    }

    var hasPictures: Bool { options.contains { $0.image != nil } }
}

extension Attention.Entry.Option {
    private static var mark: Regex<Substring> { /\s*\((?i:recommended|empfohlen)\)\s*$/ }

    /// Agents mark a suggestion in its label.
    var isSuggested: Bool { label.contains(Self.mark) }
    var title: String { label.replacing(Self.mark, with: "") }
}

extension String {
    /// Without the space around it; nil if that's all there is.
    var trimmed: String? {
        let words = trimmingCharacters(in: .whitespacesAndNewlines)
        return words.isEmpty ? nil : words
    }
}

/// How large things to tap are, and how far apart.
enum InboxSize {
    #if os(visionOS)
        static let target = 60.0
        static let gap = 12.0
    #else
        static let target = 44.0
        static let gap = 10.0
    #endif
    /// Longer lines are hard to read.
    static let measure = 680.0
}
