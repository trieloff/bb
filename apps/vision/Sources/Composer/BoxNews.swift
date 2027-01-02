import SwiftUI

/// What goes on around a message box, the most urgent first. The box says all of it
/// itself, as nothing else floats at the end of a thread: one thing in a line at its
/// head, and the rest as signs in its own row.
@MainActor
struct BoxNews {
    enum Subject: Identifiable {
        /// What waits, unfolded with all there is to answer.
        case panel(Attention.Entry, among: [Attention.Entry])
        case talk
        case undo(AttentionDesk.Undoable)
        /// The server doesn't answer.
        case cutOff
        case entry(Attention.Entry, count: Int, hasFailed: Bool)
        case asleep(ThreadSummary, until: Date)
        /// One the Inbox leaves out.
        case card(DecisionInbox.Card)
        case notice(PageNotices.Notice)
        /// Messages that the conversation doesn't show.
        case queue([QueuedMessage])
        case jobs([ActiveWork.Item])
        /// Its workers: sub-agents, and threads it started.
        case agents(count: Int, title: String, needsYou: Bool)

        var id: String {
            switch self {
            case .notice(let notice): "notice " + notice.id
            default: name
            }
        }

        /// What a test knows it by.
        var name: String {
            switch self {
            case .panel: "panel"
            case .talk: "pill-talk"
            case .undo: "undo-answer"
            case .cutOff: "pill-connection"
            case .entry, .card: "thread-strip"
            case .asleep: "pill-snooze"
            case .notice: "pill-notice"
            case .queue: "pill-queue"
            case .jobs: "pill-jobs"
            case .agents: "pill-agents"
            }
        }
    }

    /// What waited for an answer at a place, to know which one to take back. The box may go
    /// on to the next place with all it has.
    struct Known {
        private var place: MessageBox.Place?
        private var ids: Set<Attention.Entry.ID> = []

        func entries(at place: MessageBox.Place) -> Set<Attention.Entry.ID> {
            self.place == place ? ids : []
        }

        mutating func note(_ ids: [Attention.Entry.ID], at place: MessageBox.Place) {
            self.ids = entries(at: place).union(ids)
            self.place = place
        }
    }

    let shell: WebShell
    /// What has the line at the head.
    let head: Subject?
    let signs: [Subject]
    /// All that waits for an answer.
    let entries: [Attention.Entry.ID]

    var isEmpty: Bool { head == nil && signs.isEmpty }

    /// - Parameters:
    ///   - isCrowded: whether the person writes where there's little room.
    ///   - isAsking: whether the agent asks something in the box's place, which is the one thing to
    ///     answer then.
    ///   - hasWords: whether something is written there.
    ///   - known: what waited for an answer here, to know which one to take back.
    ///   - lifted: a notice the person wants to read.
    init(
        _ shell: WebShell, at place: MessageBox.Place, isCrowded: Bool, isAsking: Bool, hasWords: Bool,
        known: Set<Attention.Entry.ID>, lifted: PageNotices.Notice.ID?
    ) {
        self.shell = shell
        var subjects: [Subject] = []
        var isUnfolded = false
        let entries = place == .newThread ? [] : shell.shownEntries
        self.entries = entries.map(\.id)
        let notices =
            (shell.notices.cards.filter { $0.isAlert == true }
            + shell.notices.cards.filter { $0.isAlert != true }).map(Subject.notice)
        // First it has to be brought back, and a notice has the button for that.
        let isClosed =
            place != .newThread && shell.conversation.current?.about?.isClosed == true
        if place != .newThread {
            if !isCrowded, !isClosed, let entry = shell.unfolded(of: entries) {
                subjects.append(.panel(entry, among: entries))
                isUnfolded = true
            }
            if TalkBar.isOn(shell) { subjects.append(.talk) }
            // Only for a few seconds.
            if let undoable = shell.undoable(among: known) { subjects.append(.undo(undoable)) }
            if shell.conversation.current?.isCutOff == true { subjects.append(.cutOff) }
            if isClosed { subjects += notices }
            if !isUnfolded, let entry = entries.first {
                let hasFailed = shell.model.board.desk.failure?.entryID == entry.id
                subjects.append(.entry(entry, count: entries.count, hasFailed: hasFailed))
            }
            if let (thread, until) = shell.snoozed { subjects.append(.asleep(thread, until: until)) }
            let isAskedBelow = shell.waiting.contains { $0.id == shell.talk.askedBelow }
            if entries.isEmpty, !isAskedBelow, let card = shell.card, card.isOpen { subjects.append(.card(card)) }
        } else if TalkBar.isOn(shell) {
            subjects.append(.talk)
        }
        if !isClosed { subjects += notices }
        if let index = subjects.firstIndex(where: { $0.isLifted(lifted) }) {
            subjects.insert(subjects.remove(at: index), at: 0)
        }
        if place != .newThread { subjects += shell.background }
        (head, signs) = Self.arrange(subjects, isCrowded: isCrowded, isAsking: isAsking, hasWords: hasWords)
    }

    static func arrange(
        _ subjects: [Subject], isCrowded: Bool, isAsking: Bool = false, hasWords: Bool
    ) -> (head: Subject?, signs: [Subject]) {
        let place = subjects.firstIndex { $0.canLead(isCrowded: isCrowded) && !(isAsking && $0.onlyWaits) }
        var signs = subjects
        let head = place.map { signs.remove(at: $0) }
        // What is being written needs the room.
        if isCrowded, hasWords { signs = signs.filter(\.isUrgent) }
        return (head, signs)
    }
}

extension BoxNews.Subject {
    /// Whether it has more to read and to touch than a line.
    var isPanel: Bool {
        switch self {
        case .panel: true
        case .notice(let notice): notice.isOpen == true
        default: false
        }
    }

    /// Whether it's what waits, with all there is to answer.
    var isUnfolded: Bool { if case .panel = self { true } else { false } }

    /// Whether it's worth a line of its own, if nothing before it has that.
    fileprivate func canLead(isCrowded: Bool) -> Bool {
        switch self {
        case .talk: true
        case .panel, .undo, .cutOff, .entry, .asleep, .card: !isCrowded
        case .notice(let notice): !isCrowded || notice.isAlert == true && !notice.isShort
        case .queue, .jobs, .agents: false
        }
    }

    /// Whether it's something else to answer, which nobody unfolded.
    fileprivate var onlyWaits: Bool {
        switch self {
        case .entry, .card: true
        default: false
        }
    }

    /// Whether it can't wait until something is written.
    fileprivate var isUrgent: Bool {
        switch self {
        case .undo, .cutOff, .talk: true
        case .queue(let messages): messages.contains(where: \.isBad)
        case .notice(let notice): notice.isAlert == true
        default: false
        }
    }

    /// One that folds is only lifted while it's open.
    fileprivate func isLifted(_ id: PageNotices.Notice.ID?) -> Bool {
        guard case .notice(let notice) = self, notice.id == id else { return false }
        return notice.toggle == nil || notice.isOpen == true
    }

    // MARK: - As a sign

    var symbol: String {
        switch self {
        case .panel(let entry, _), .entry(let entry, _, _): entry.kind.symbol
        case .talk: "waveform"
        case .undo: "arrow.uturn.backward"
        case .cutOff: "wifi.exclamationmark"
        case .asleep: "moon.zzz.fill"
        case .card: Attention.Entry.Kind.question.symbol
        case .notice(let notice): PageMenuIcon.symbol(for: notice.icon) ?? "exclamationmark.circle"
        case .queue: "text.append"
        case .jobs: "apple.terminal"
        case .agents: AppTab.work.symbol
        }
    }

    /// The same where colours aren't told apart: what its colour alone would say has a sign.
    var plainSymbol: String {
        switch self {
        case .entry(_, _, hasFailed: true): "exclamationmark.triangle.fill"
        case .queue(let messages) where messages.contains(where: \.isBad): "exclamationmark.triangle.fill"
        case .notice(let notice) where notice.isAlert == true: "exclamationmark.triangle.fill"
        case .agents(_, _, needsYou: true): Attention.Entry.Kind.question.symbol
        default: symbol
        }
    }

    var shade: Shade {
        switch self {
        case .panel(let entry, _): entry.kind.shade
        case .entry(let entry, _, let hasFailed): hasFailed ? .alarming : entry.kind.shade
        case .card: Attention.Entry.Kind.question.shade
        case .undo, .talk: .link
        case .cutOff: .alarming
        case .notice(let notice): notice.isAlert == true ? .alarming : .softWords
        case .queue(let messages): messages.contains(where: \.isBad) ? .alarming : .softWords
        case .agents(_, _, let needsYou): needsYou ? Attention.Entry.Kind.question.shade : .softWords
        case .asleep, .jobs: .softWords
        }
    }

    /// What stands beside the sign, if there's room for it.
    var label: String? {
        switch self {
        case .panel, .talk, .cutOff, .asleep, .notice: nil
        case .undo: "Undo"
        case .entry(_, let count, _): count.formatted()
        case .card(let card): card.items.count { $0.state == .open }.formatted()
        case .queue(let messages): Self.shown(messages).count.formatted()
        case .jobs(let items): items.count.formatted()
        case .agents(let count, _, _): count.formatted()
        }
    }

    /// What it's about, for a menu and VoiceOver.
    var spoken: String {
        switch self {
        case .panel(let entry, _): entry.short ?? entry.text
        case .talk: "Talk"
        case .undo(let undoable): "Undo, \(undoable.text)"
        case .cutOff: "Connection lost, try again"
        case .entry(let entry, let count, let hasFailed):
            "\(hasFailed ? "Not sent" : "\(count) open"), \(entry.short ?? entry.text)"
        case .asleep(_, let until): "Snoozed until \(until.when(from: .now, in: .sentence))"
        case .card(let card): "\(card.items.count { $0.state == .open }) open, \(card.summary)"
        case .notice(let notice): notice.title
        case .queue(let messages):
            messages.contains(where: \.isBad)
                ? "\(Self.shown(messages).count) not sent" : "\(messages.count) queued"
        case .jobs(let items): items.count == 1 ? "1 job" : "\(items.count) jobs"
        case .agents(let count, let title, let needsYou):
            "\(Word.workers(count))\(needsYou ? ", needs you" : ""), \(title)"
        }
    }

    private static func shown(_ messages: [QueuedMessage]) -> [QueuedMessage] {
        let bad = messages.filter(\.isBad)
        return bad.isEmpty ? messages : bad
    }

    /// Whose place it is that a panel opens from.
    var pill: Pill? {
        switch self {
        case .entry, .card: .decisions
        case .queue: .queue
        case .jobs: .jobs
        case .agents: .agents
        default: nil
        }
    }
}

// MARK: - What there is

extension WebShell {
    private var board: ThreadBoard { model.board }

    /// What waits here. What the thread's agent or the page asks in the message box's
    /// place needs no line above it, nor does what the talk asks below the fold.
    fileprivate var shownEntries: [Attention.Entry] {
        let isAsking = ask != nil && askEntry == nil || isPageAsking
        return waiting.filter { entry in
            if entry.id == talk.askedBelow { return false }
            if isAsking, entry.threadID == thread?.threadID, case .interaction = entry.source {
                return false
            }
            return true
        }
    }

    /// The one to answer here. While the person writes a message, the
    /// conversation needs the room.
    fileprivate func unfolded(of entries: [Attention.Entry]) -> Attention.Entry? {
        guard inbox.unfolds, !composer.isEditing, let thread,
            inbox.unfolded?.threadID == thread.threadID
        else { return nil }
        return inbox.front(of: entries)
    }

    /// The answer to take back, unless the list beside it says so.
    fileprivate func undoable(among known: Set<Attention.Entry.ID>) -> AttentionDesk.Undoable? {
        guard !(inbox.unfolds && inbox.isInFront && inbox.hasList),
            let undoable = board.desk.undoable, known.contains(undoable.entryID)
        else { return nil }
        return undoable
    }

    fileprivate var snoozed: (thread: ThreadSummary, until: Date)? {
        guard profile.id == model.activeProfileID, let decisions = board.decisions,
            let thread = thread.flatMap({ board.thread($0.threadID) }),
            decisions.isSnoozed(thread, at: .now), let snooze = decisions.snoozes[thread.id]
        else { return nil }
        return (thread, snooze.until)
    }

    /// What goes on without the person.
    fileprivate var background: [BoxNews.Subject] {
        guard let conversation = conversation.current else { return [] }
        var subjects: [BoxNews.Subject] = []
        let hidden = conversation.pending.hidden
        if !hidden.isEmpty { subjects.append(.queue(hidden)) }
        // Until the app shows the thread itself, the page tells of it.
        guard conversation.phase == .ready else { return subjects }
        let jobs = conversation.work.part(.jobs).flatMap(\.items)
        if !jobs.isEmpty { subjects.append(.jobs(jobs)) }
        let threads = board.atWork(for: conversation.threadID)
        let others = conversation.work.part(.agents).flatMap(\.items)
        if !threads.isEmpty || !others.isEmpty {
            subjects.append(
                .agents(
                    count: threads.count + others.count,
                    title: threads.first?.title ?? others.first?.title ?? "Worker",
                    needsYou: threads.contains { board.standing(of: $0).asks }))
        }
        return subjects
    }
}

// MARK: - What it leads to

extension BoxNews {
    private var board: ThreadBoard { shell.model.board }
    private var focus: InboxFocus { shell.inbox }

    /// What a touch on it does.
    func open(_ subject: Subject, lift: (PageNotices.Notice.ID) -> Void) {
        switch subject {
        case .panel(let entry, _), .entry(let entry, _, _): show(entry)
        case .talk: openTalk()
        case .undo: undo()
        case .cutOff: reconnect()
        case .asleep(let thread, _): wake(thread)
        case .card: showCard()
        case .notice(let notice):
            lift(notice.id)
            if let toggle = notice.toggle, notice.isOpen != true { shell.notices.press(toggle) }
        case .queue, .jobs, .agents:
            shell.composer.interrupt()
            shell.openPill = subject.pill
        }
    }

    func show(_ entry: Attention.Entry) {
        if focus.unfolds { unfold(entry) } else { shell.show(entry) }
    }

    func showCard() {
        shell.composer.requestFocus(false)
        shell.isShowingCard = true
    }

    private func unfold(_ entry: Attention.Entry) {
        guard let thread = shell.thread else { return }
        shell.composer.requestFocus(false)
        withAnimation(.unlessStill()) {
            focus.unfold(entry.id, in: thread.threadID)
        }
    }

    private func openTalk() {
        shell.composer.requestFocus(false)
        shell.talk.show(full: true)
    }

    /// How far a snooze is, for a ring in place of its sign.
    func progress(of subject: Subject) -> ProgressSign? {
        guard case .asleep(let thread, let until) = subject, let snooze = board.decisions?.snoozes[thread.id]
        else { return nil }
        return .snooze(since: snooze.since, until: until)
    }

    func undo() { Task { await board.desk.undo() } }
    func wake(_ thread: ThreadSummary) { Task { await board.perform(.wake, on: thread) } }
    func reconnect() { shell.conversation.current?.reconnect() }

    func take(_ choice: AttentionChoice, for entry: Attention.Entry) {
        switch choice.effect {
        case .answer(let answer):
            Task { await board.answer(answer, to: entry, saying: choice.receipt) }
        case .openThread: shell.open(threadID: entry.threadID)
        case .enterSecret, .readPlan, .answerQuestions, .write:
            if !focus.unfolds {
                shell.show(entry)
            } else if choice.effect == .answerQuestions {
                unfold(entry)
            } else {
                focus.take(choice, for: entry, on: board) { _ in }
            }
        }
    }
}

/// The one thing with a line at the box's head: a sign, a few words, and one button.
struct BoxHead: View {
    let news: BoxNews
    let subject: BoxNews.Subject

    private var shell: WebShell { news.shell }

    var body: some View {
        switch subject {
        case .panel(let entry, let entries):
            // Nothing of the window's environment gets here.
            InboxPanel(shell: shell, entries: entries, entry: entry)
                .id(entry.id)
                .environment(shell.model)
        case .talk: TalkBar(shell: shell, isInBox: true)
        case .undo(let undoable): undo(undoable)
        case .cutOff: cutOff
        case .entry(let entry, let count, _): open(entry, count: count).modifier(place)
        case .asleep(let thread, let until): asleep(thread, until: until)
        case .card(let card): leftOut(card).modifier(place)
        case .notice(let notice): NoticeCard(notices: shell.notices, notice: notice, isInBox: true)
        case .queue, .jobs, .agents: EmptyView()
        }
    }

    private var place: PillFrame { PillFrame(composer: shell.composer, pills: [.decisions]) }

    // MARK: - What waits

    private func open(_ entry: Attention.Entry, count: Int) -> some View {
        StripLine(symbol: entry.kind.symbol, shade: entry.kind.shade, spoken: entry.kind.spoken) {
            news.show(entry)
        } words: {
            Text(entry.short ?? entry.text).bold()
            HStack(spacing: 4) {
                if let failure = shell.model.board.desk.failure, failure.entryID == entry.id {
                    Text(failure.reason)
                } else {
                    TimelineView(.everyMinute) { time in
                        Text(count > 1 ? "\(count) open" : entry.standing(at: time.date))
                            .accessibilityLabel(count > 1 ? "\(count) open" : entry.spokenStanding(at: time.date))
                    }
                }
                Image(systemName: shell.inbox.unfolds ? "chevron.up" : "chevron.forward")
                    .font(.caption.bold())
                    .accessibilityHidden(true)
            }
            .font(.subheadline)
            .foregroundStyle(Shade.softWords)
        } button: {
            if entry.actsFromMenu {
                Menu { actions(entry) } label: { Label("Actions", systemImage: "ellipsis") }
                    .labelStyle(.iconOnly)
                    .buttonStyle(AttentionButtonStyle(tone: .plain, height: 40))
                    .accessibilityLabel("Actions")
                    .accessibilityIdentifier("strip-actions")
            } else if let choice = entry.mainChoice {
                Button { news.take(choice, for: entry) } label: {
                    HStack(spacing: 7) {
                        Swatch(code: choice.swatch)
                        Text(choice.short ?? choice.title)
                    }
                    .frame(maxWidth: 150)
                    .fixedSize(horizontal: true, vertical: false)
                }
                .buttonStyle(AttentionButtonStyle(tone: .plain, isMain: true, height: 40))
                .accessibilityLabel(choice.title)
                .accessibilityIdentifier("strip-answer")
            }
        }
        .accessibilityIdentifier("thread-strip")
    }

    private func actions(_ entry: Attention.Entry) -> some View {
        ForEach(entry.choices.filter { $0.effect != .openThread }) { choice in
            Button {
                news.take(choice, for: entry)
            } label: {
                Label(choice.title, systemImage: choice.symbol)
                if let subtitle = choice.subtitle { Text(subtitle) }
            }
        }
    }

    private func undo(_ undoable: AttentionDesk.Undoable) -> some View {
        StripLine(symbol: AttentionSymbol.calm, shade: .going, spoken: "Done") {
            Text(undoable.text).bold()
        } button: {
            Button(action: news.undo) {
                Label("Undo", systemImage: "arrow.uturn.backward").labelStyle(.titleAndIcon)
            }
            .buttonStyle(AttentionButtonStyle(tone: .plain, height: 40))
            .accessibilityIdentifier("undo-answer")
        }
    }

    /// A card the Inbox leaves out, as while its thread is snoozed.
    private func leftOut(_ card: DecisionInbox.Card) -> some View {
        let kind = Attention.Entry.Kind.question
        return StripLine(symbol: kind.symbol, shade: kind.shade, spoken: kind.spoken) {
            news.showCard()
        } words: {
            Text(card.summary).bold()
            Text(card.outline).font(.subheadline).foregroundStyle(Shade.softWords)
        } button: {
            EmptyView()
        }
        .accessibilityIdentifier("thread-strip")
    }

    // MARK: - What stands in the way

    private func asleep(_ thread: ThreadSummary, until: Date) -> some View {
        StripLine(symbol: "moon.zzz.fill", progress: news.progress(of: .asleep(thread, until: until)), spoken: "Snoozed") {
            Text("Until \(until.when(from: .now, in: .sentence))").bold()
        } button: {
            Button("Wake") { news.wake(thread) }
                .buttonStyle(AttentionButtonStyle(tone: .plain, height: 40))
        }
        .accessibilityIdentifier("strip-snoozed")
    }

    private var cutOff: some View {
        StripLine(symbol: "wifi.exclamationmark", spoken: "") {
            Text("Connection lost").bold()
        } button: {
            Button("Try again", action: news.reconnect)
                .buttonStyle(AttentionButtonStyle(tone: .plain, height: 40))
        }
        .accessibilityIdentifier("strip-cut-off")
    }
}

extension WebShell {
    /// What waits in this thread, and in those that belong to it, the most
    /// urgent first.
    var waiting: [Attention.Entry] {
        guard profile.id == model.activeProfileID, let thread,
            let attention = model.board.desk.attention
        else { return [] }
        return attention.stops(first: thread.threadID).flatMap(\.entries)
            .filter { $0.belongs(to: thread.threadID) }
    }

    /// What the thread's agent stopped for, as the Inbox has it, where that takes
    /// the place of the page's own form. There it can be put off and taken back.
    var askEntry: Attention.Entry? {
        guard inbox.unfolds, inbox.isInFront, let ask else { return nil }
        return waiting.first { $0.isAnswerable && $0.source == .interaction(id: ask.id) }
    }

    /// Whether the agent has its answer, or is about to get it.
    var hasAnsweredAsk: Bool {
        guard let ask, inbox.given.contains(ask.id), model.board.desk.attention != nil else {
            return false
        }
        return !waiting.contains { $0.source == .interaction(id: ask.id) }
    }

    /// To the Inbox, or where the thread itself asks if there is none.
    func show(_ entry: Attention.Entry) {
        guard let thread else { return }
        composer.requestFocus(false)
        if let onShowInbox {
            onShowInbox(thread, entry.id)
        } else if entry.threadID != thread.threadID {
            open(threadID: entry.threadID)
        } else if hasOpenCard {
            isShowingCard = true
        }
    }
}

/// How most of them look: a sign, a few words, and one button.
struct StripLine<Words: View, Trailing: View>: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let symbol: String
    /// In its place, how far something is.
    let progress: ProgressSign?
    /// The sign's own colour. The line itself has none, or it would outdo the
    /// conversation.
    let shade: Shade
    /// What the sign says; empty if the words do.
    let spoken: String
    /// What the words lead to, if they do.
    let action: (() -> Void)?
    @ViewBuilder let words: Words
    @ViewBuilder let button: Trailing

    init(
        symbol: String, progress: ProgressSign? = nil, shade: Shade = .words, spoken: String,
        action: (() -> Void)? = nil,
        @ViewBuilder words: () -> Words, @ViewBuilder button: () -> Trailing
    ) {
        self.symbol = symbol
        self.progress = progress
        self.shade = shade
        self.spoken = spoken
        self.action = action
        self.words = words()
        self.button = button()
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: BoxSize.radius, style: .continuous)
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: 10))
        layout {
            if let action {
                Button(action: action) { label }.buttonStyle(.plain).lightsUp(in: shape)
            } else {
                label
            }
            button.layoutPriority(1)
        }
        .foregroundStyle(Shade.words)
        .padding(.leading, 16)
        .padding(.trailing, 8)
        .padding(.vertical, 5)
        .accessibilityElement(children: .contain)
    }

    private var label: some View {
        HStack(spacing: 11) {
            Group {
                if let progress { ProgressRing(sign: progress) } else { Image(sign: symbol).signed(in: shade) }
            }
                .font(.title3)
                .accessibilityLabel(spoken)
                .accessibilityHidden(spoken.isEmpty)
            VStack(alignment: .leading, spacing: 1) { words }
                .lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
                .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, minHeight: Self.height, alignment: .leading)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    #if os(visionOS)
        private static var height: Double { 60 }
    #else
        private static var height: Double { Reach.hand }
    #endif
}

/// Lies behind the page, and opens the card where the line above the message
/// box is, which has no view controller of its own to open one from.
struct ThreadDecisionPlace: View {
    let shell: WebShell

    var body: some View {
        GeometryReader { proxy in
            let place = proxy.frame(in: .global)
            let line = (shell.composer.pillFrames[.decisions] ?? .zero).offsetBy(dx: -place.minX, dy: -place.minY)
            Color.clear.modifier(
                ThreadDecisionPopover(shell: shell, anchor: .rect(.rect(line))))
        }
    }
}
