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
    /// How it came there; nil if it's simply there.
    private(set) var arrival: Arrival?
    /// The one whose answer was taken back, or didn't go out.
    private(set) var returned: Stop.ID?
    /// What's for other devices, with what was ticked off of it.
    private(set) var elsewhere: [Entry] = []
    /// Whether that's unfolded.
    var showsElsewhere = false
    /// What was ticked off, and is still there to see.
    private(set) var ticks: [Tick] = []
    /// Answers begun, by entry: they wait while the person looks at others.
    private var drafts: [Entry.ID: InboxDraft] = [:]

    /// The window's, to pass on what waits.
    @ObservationIgnored weak var shell: WebShell?
    var sheet: InboxSheet?
    /// What a thread's action asks first.
    var prompt: ThreadPrompt?
    /// Whose card to take away, once the person has said so.
    var clearing: Attention.Entry?
    /// Whether the keyboard takes room and the arrows.
    var isWriting = false
    /// Whether the answers lie on the flat half of a folded iPhone Duo.
    var isOnDesk = false

    /// Whether what a thread waits for unfolds in its message box, where the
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

    /// How high the message box is with the one in front, and was with the one before.
    @ObservationIgnored var boxHeight = (now: 0.0, before: 0.0)

    @ObservationIgnored private var attention: Attention?
    /// Where the one in front was in the pile when it was last there.
    @ObservationIgnored private var lastPlace = 0
    /// What was answered here, until it's back.
    @ObservationIgnored private var answered: Set<Entry.ID> = []
    @ObservationIgnored private var first: String?
    @ObservationIgnored private var fading: Task<Void, Never>?
    /// How long what's done stays in view.
    @ObservationIgnored var pause = Duration.seconds(0.45)
    @ObservationIgnored var tickTime = usualTickTime
    #if DEBUG
        /// UI tests on a slow Mac have it stay for longer.
        static var usualTickTime = Duration.seconds(6)
    #else
        private static let usualTickTime = Duration.seconds(6)
    #endif
    @ObservationIgnored private var quest: Quest?
    @ObservationIgnored var searchTime = Duration.seconds(10)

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
        let waiting = Set(((attention?.entries ?? []) + (attention?.elsewhere ?? [])).map(\.id))
        // One that comes back was taken back.
        ticks.removeAll { $0.hasLeft && waiting.contains($0.id) }
        for index in ticks.indices where !waiting.contains(ticks[index].id) {
            ticks[index].hasLeft = true
        }
        arrange()
    }

    private func arrange() {
        var all = attention ?? Attention()
        let waiting = Set((all.entries + all.elsewhere).map(\.id))
        all.entries += ticks.map(\.entry).filter { !waiting.contains($0.id) }
        all = all.meant(for: all.device)
        elsewhere = all.elsewhere
        if elsewhere.isEmpty { showsElsewhere = false }
        let before = stops.map(\.id)
        stops = first.map { all.stops(first: $0) } ?? all.stops
        if let back = stops.first(where: { answered.contains($0.id) && !before.contains($0.id) }) {
            answered.remove(back.id)
            returned = back.id
        }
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

    private func show(atOnce isAtOnce: Bool = false) {
        let next = stops.first { $0.id == selection }
        let place = stops.firstIndex { $0.id == selection }
        defer { if let place { lastPlace = place } }
        // Without fading: one that stops halfway would leave the old card there.
        guard next != shown else { return }
        let isAnother = next?.id != shown?.id
        // The place of one that was answered is that of the next by now.
        if isAnother {
            arrival = isAtOnce || shown == nil ? nil : Arrival(side: place.map { $0 < lastPlace ? .before : .after })
        }
        shown = next
        if isAnother {
            boxHeight.before = boxHeight.now
            unfoldShown()
        }
    }

    func isWaiting(_ id: Stop.ID) -> Bool { stops.contains { $0.id == id } }

    // MARK: - Going through it

    /// - Parameter isAtOnce: for who goes through them with the keys.
    func go(to id: Stop.ID?, atOnce isAtOnce: Bool = false) {
        guard let id, isWaiting(id) else { return }
        if id == selection { return unfoldShown() }
        selection = id
        isWriting = false
        show(atOnce: isAtOnce)
    }

    /// Where the one in front is, from 1.
    var place: Int? { stops.firstIndex { $0.id == shown?.id }.map { $0 + 1 } }

    func neighbour(_ steps: Int) -> Stop? {
        guard let index = stops.firstIndex(where: { $0.id == selection }),
            stops.indices.contains(index + steps)
        else { return nil }
        return stops[index + steps]
    }

    /// What comes up once the one in front is answered, and what after that.
    func next(_ count: Int) -> [Stop] {
        guard let shown else { return [] }
        let others = stops.filter { $0.id != shown.id }
        // One that's answered has left, and the next one has its place.
        let place = min(stops.firstIndex { $0.id == shown.id } ?? lastPlace, others.count)
        return Array((others[place...] + others[..<place]).prefix(count))
    }

    func move(by steps: Int, atOnce isAtOnce: Bool = false) {
        go(to: neighbour(steps)?.id, atOnce: isAtOnce)
    }

    /// Goes to what a thread waits with, or to one entry of it.
    func reveal(_ entry: Entry.ID?, of threadID: String) {
        let stop =
            stops.first { $0.entries.contains { $0.id == entry } }
            ?? stops.first { $0.entries.contains { $0.belongs(to: threadID) } }
        go(to: stop?.id)
    }

    /// Goes to what was in front at a stop on the way back or forward, or else to another
    /// thing its thread waits for. False if there's none.
    func goBack(to stop: Journey.Stop) -> Bool {
        let own = stops.filter {
            switch $0 {
            case .one(let entry): entry.threadID == stop.thread?.threadID
            case .loose: stop.isLooseEnds
            }
        }
        guard let next = own.first(where: { $0.id == stop.entry }) ?? own.first else { return false }
        go(to: next.id)
        return true
    }

    /// What someone came here for, as from a widget.
    private struct Quest {
        let threadID: String
        let entryID: Entry.ID?
        /// When it was first looked for, and what was in front then.
        var attempt: (time: ContinuousClock.Instant, selection: Stop.ID?)?
        var isOver = false
    }

    /// Goes to it once it's there. That may be after the first look, unless the person
    /// went on meanwhile or so much time has passed that someone else answered it.
    func seek(_ entry: Entry.ID?, of threadID: String?) {
        guard let threadID else { return quest = nil }
        var next = quest ?? Quest(threadID: threadID, entryID: entry)
        if next.threadID != threadID || next.entryID != entry {
            next = Quest(threadID: threadID, entryID: entry)
        }
        defer { quest = next }
        guard attention != nil, !next.isOver else { return }
        if let attempt = next.attempt,
            attempt.selection != selection || .now - attempt.time > searchTime
        {
            return next.isOver = true
        }
        next.isOver = stops.contains {
            $0.entries.contains { entry == nil ? $0.belongs(to: threadID) : $0.id == entry }
        }
        // Until then, another of the thread's things does.
        if next.isOver || next.attempt == nil { reveal(entry, of: threadID) }
        next.attempt = next.attempt ?? (.now, selection)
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
        answered.insert(entry.id)
        if returned == entry.id { returned = nil }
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
                entry.putOff(until: date), to: entry, saying: "Back \(date.when(from: .now, in: .sentence))", on: board)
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
        guard !ticks.contains(where: { $0.id == entry.id }) else {
            // The server may still be asked to take the last one off.
            if case .card(let itemID) = entry.source { _ = board.desk.tickAgain(itemID, on: entry.threadID) }
            return
        }
        ticks.append(Tick(entry: entry))
        give(entry.act(.done), to: entry, saying: "Done", on: board)
        fade()
    }

    /// The desk takes a tick off as soon as the person does, and has it again if the server refuses.
    func isTicked(_ entry: Entry, on board: ThreadBoard) -> Bool {
        isInView(entry) && board.desk.ticks.contains { $0.id == entry.id }
    }

    private func isInView(_ entry: Entry) -> Bool { ticks.contains { $0.id == entry.id } }

    /// Takes the tick off again, also once the answer has gone out.
    func untick(_ entry: Entry, on board: ThreadBoard) {
        // It stays where it is until the server has said.
        fading?.cancel()
        if board.desk.undoable?.entryID == entry.id {
            Task {
                await board.desk.undo()
                fade()
            }
        } else if case .card(let itemID) = entry.source {
            let item = DecisionInbox.Card.Item(id: itemID, kind: .loose, text: entry.text, state: .done)
            Task {
                defer { fade() }
                switch await board.desk.takeOff(entry) {
                case .off: break
                case .stands: return
                case .again:
                    ticks.removeAll { $0.id == entry.id }
                    return tick(entry, on: board)
                case .isOut:
                    board.desk.reopened(entry.id)
                    guard await board.decide(.act(.reopen, on: item, of: entry.threadID)) else {
                        return board.desk.putBack(entry, because: board.cardCalls.failures[entry.threadID])
                    }
                }
                ticks.removeAll { $0.id == entry.id }
                arrange()
            }
        }
    }

    /// Takes what's ticked off out of view.
    func clearTicks() {
        fading?.cancel()
        withAnimation(.unlessStill()) {
            ticks.removeAll()
            arrange()
        }
    }

    /// Each tick starts the time anew, so that rows don't move under a finger.
    private func fade() {
        fading?.cancel()
        guard !ticks.isEmpty else { return }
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

    /// Whether it takes the whole window.
    var isLarge: Bool { if case .pictures = self { true } else { false } }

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

/// How large things to tap are, and how far apart.
enum InboxSize {
    #if os(visionOS)
        static let target = 60.0
        static let gap = 12.0
    #else
        static let target = Reach.hand
        static let gap = 8.0
    #endif
    /// Longer lines are hard to read.
    static let measure = 680.0
}
