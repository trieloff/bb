import SwiftUI

/// What goes on around a thread, above its message box: what it wants from the
/// person, with the suggested answer on it, what runs in the background, the
/// messages that wait and the agents that work for it. What stands in the way of
/// the thread, such as that it's snoozed, is said in the same row, and so is what
/// the page can't leave unsaid. There's never a second row.
struct ThreadStrip: View {
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    let shell: WebShell
    /// Whether what is being written needs the room. Only the messages that wait
    /// show then, as the one just sent may be among them.
    var isCrowded = false
    /// What waited for an answer here, to know which one to take back.
    @State private var known: Set<Attention.Entry.ID> = []

    private var board: ThreadBoard { shell.model.board }
    private var focus: InboxFocus { shell.inbox }

    /// What has the first place.
    private enum Lead {
        case undo(AttentionDesk.Undoable)
        case cutOff
        case entry(Attention.Entry, count: Int)
        case asleep(ThreadSummary, until: Date)
        /// One the Inbox leaves out.
        case card(DecisionInbox.Card)
    }

    var body: some View {
        let entries = entries
        let unfolded = isCrowded ? nil : unfolded(of: entries)
        let lead = isCrowded ? nil : lead(entries, isUnfolded: unfolded != nil)
        let pills = pills(lead, isUnfolded: unfolded != nil)
        let hasPills = unfolded != nil || !pills.isEmpty
        if hasPills {
            VStack(spacing: 8) {
                if let unfolded {
                    // Nothing of the window's environment gets here.
                    InboxPanel(shell: shell, entries: entries, entry: unfolded)
                        .id(unfolded.id)
                        .environment(shell.model)
                }
                if !pills.isEmpty {
                    PillRow(shell: shell, pills: pills) {
                        switch lead {
                        case .undo(let undoable): undo(undoable)
                        case .cutOff: cutOff
                        case .entry(let entry, let count): open(entry, count: count)
                        case .asleep(let thread, let until): asleep(thread, until: until)
                        case .card(let card): leftOut(card)
                        case nil: EmptyView()
                        }
                    }
                }
            }
            .onChange(of: entries.map(\.id), initial: true) { _, ids in known.formUnion(ids) }
        }
        PageCards(notices: shell.notices, isCrowded: isCrowded, hasPills: hasPills)
    }

    // MARK: - What there is

    private func lead(_ entries: [Attention.Entry], isUnfolded: Bool) -> Lead? {
        // Only for a few seconds.
        if let undoable { return .undo(undoable) }
        if shell.conversation.current?.isCutOff == true { return .cutOff }
        if isUnfolded { return nil }
        if let entry = entries.first { return .entry(entry, count: entries.count) }
        if let (thread, until) = snoozed { return .asleep(thread, until: until) }
        if let card = shell.card, card.isOpen { return .card(card) }
        return nil
    }

    private typealias Item = (pill: Pill, words: PillWords, action: () -> Void)

    private func pills(_ lead: Lead?, isUnfolded: Bool) -> [Item] {
        var pills: [Item] = []
        switch lead {
        case .undo(let undoable):
            let words = PillWords(
                symbol: "arrow.uturn.backward", title: undoable.text, words: "Undo")
            pills.append((.decisions, words, { Task { await board.desk.undo() } }))
        case .cutOff:
            let words = PillWords(
                symbol: "wifi.exclamationmark", shade: .words, title: "Connection lost", words: "Try again")
            pills.append((.connection, words, reconnect))
        case .entry(let entry, let count):
            let hasFailed = board.desk.failure?.entryID == entry.id
            let words = PillWords(
                symbol: entry.kind.symbol, shade: hasFailed ? .alarming : entry.kind.shade,
                title: entry.short ?? entry.text, words: hasFailed ? "Not sent" : "\(count) open",
                count: count)
            pills.append((.decisions, words, { show(entry) }))
        case .asleep(let thread, let until):
            let words = PillWords(
                symbol: "moon.zzz.fill", shade: .words, title: Self.sleep(until: until),
                words: until.appointment(from: .now), offer: "Wake")
            pills.append((.snooze, words, { wake(thread) }))
        case .card(let card):
            let kind = Attention.Entry.Kind.question
            let count = card.items.count { $0.state == .open }
            let words = PillWords(
                symbol: kind.symbol, shade: kind.shade, title: card.summary,
                words: "\(count) open", count: count)
            pills.append((.decisions, words, showCard))
        case nil: break
        }
        if !isCrowded, let jobs { pills.append((.jobs, jobs, action(.jobs))) }
        if let queue { pills.append((.queue, queue, action(.queue))) }
        if !isCrowded, let agents { pills.append((.agents, agents, action(.agents))) }
        if isUnfolded || !pills.isEmpty, let notice {
            let toggle = notice.toggle
            let words = PillWords(
                symbol: PageMenuIcon.symbol(for: notice.icon) ?? "exclamationmark.circle", shade: .alarming,
                title: notice.title, words: notice.title)
            pills.append((.notice, words, { if let toggle { shell.notices.press(toggle) } }))
        }
        return pills
    }

    /// What can't go on without the person, as the page says it. With nothing else
    /// there it has a line of its own.
    private var notice: PageNotices.Notice? {
        shell.notices.state.cards.first { $0.isShort && $0.isAlert == true }
    }

    private func action(_ pill: Pill) -> () -> Void {
        {
            shell.composer.interrupt()
            shell.openPill = pill
        }
    }

    /// What the agent has going, once the app shows the thread itself. Until then
    /// the page tells of it.
    private var work: [ActiveWork] {
        guard let conversation = shell.conversation.current, conversation.phase == .ready else {
            return []
        }
        return conversation.work
    }

    private var jobs: PillWords? {
        let jobs = work.part(.jobs)
        let items = jobs.flatMap(\.items)
        guard let first = items.first else { return nil }
        return PillWords(
            symbol: "gearshape.2", title: first.title ?? jobs[0].title,
            words: items.count == 1 ? "1 job" : "\(items.count) jobs", count: items.count)
    }

    private var queue: PillWords? {
        guard let queue = shell.conversation.current?.pending.queue, let first = queue.first else {
            return nil
        }
        let bad = queue.filter(\.isBad)
        let shown = bad.first ?? first
        let isHeld = bad.isEmpty && shell.conversation.current?.pending.cause != nil
        return PillWords(
            symbol: "text.append", shade: bad.isEmpty ? .softWords : .alarming,
            // The conversation has them, and says why.
            title: isHeld ? "On hold" : shown.text ?? shown.title,
            words: bad.isEmpty ? "\(queue.count) queued" : "\(bad.count) not sent",
            count: bad.isEmpty ? queue.count : bad.count)
    }

    private var agents: PillWords? {
        guard let conversation = shell.conversation.current, conversation.phase == .ready else {
            return nil
        }
        let threads = board.threads.atWork(for: conversation.threadID)
        let others = work.part(.agents).flatMap(\.items)
        let count = threads.count + others.count
        guard count > 0 else { return nil }
        return PillWords(
            symbol: "arrow.triangle.branch",
            shade: threads.contains { $0.state == .needsYou }
                ? Attention.Entry.Kind.question.shade : .softWords,
            title: threads.first?.title ?? others.first?.title ?? "Sub-agent",
            words: count == 1 ? "1 agent" : "\(count) agents", count: count)
    }

    /// The answer to take back, unless the list beside it says so.
    private var undoable: AttentionDesk.Undoable? {
        guard !(focus.unfolds && focus.isInFront && focus.hasList),
            let undoable = board.desk.undoable, known.contains(undoable.entryID)
        else { return nil }
        return undoable
    }

    /// The one to answer here. While the person writes a message, the
    /// conversation needs the room.
    private func unfolded(of entries: [Attention.Entry]) -> Attention.Entry? {
        guard focus.unfolds, !shell.composer.isEditing, let thread = shell.thread,
            focus.unfolded?.threadID == thread.threadID
        else { return nil }
        return focus.front(of: entries)
    }

    private func show(_ entry: Attention.Entry) {
        if focus.unfolds { unfold(entry) } else { shell.show(entry) }
    }

    private func showCard() {
        shell.composer.requestFocus(false)
        shell.isShowingCard = true
    }

    private func unfold(_ entry: Attention.Entry) {
        guard let thread = shell.thread else { return }
        shell.composer.requestFocus(false)
        withAnimation(reducesMotion ? nil : .snappy) { focus.unfold(entry.id, in: thread.threadID) }
    }

    /// What the thread's agent asks in the message box's place needs no line
    /// above it.
    private var entries: [Attention.Entry] {
        let isAsking = shell.ask != nil && shell.askEntry == nil
        return shell.waiting.filter { entry in
            if isAsking, entry.threadID == shell.thread?.threadID,
                case .interaction = entry.source
            {
                return false
            }
            return true
        }
    }

    // MARK: - What waits

    private func open(_ entry: Attention.Entry, count: Int) -> some View {
        StripLine(symbol: entry.kind.symbol, shade: entry.kind.shade, spoken: entry.kind.spoken) {
            show(entry)
        } words: {
            Text(entry.short ?? entry.text).bold()
            HStack(spacing: 4) {
                if let failure = board.desk.failure, failure.entryID == entry.id {
                    Text(failure.reason)
                } else {
                    TimelineView(.everyMinute) { time in
                        Text(count > 1 ? "\(count) open" : entry.standing(at: time.date))
                    }
                }
                Image(systemName: focus.unfolds ? "chevron.up" : "chevron.forward").font(.caption.bold())
                    .accessibilityHidden(true)
            }
            .font(.subheadline)
            .foregroundStyle(Shade.softWords)
        } button: {
            if entry.actsFromMenu {
                Menu { actions(entry) } label: { Label("Actions", systemImage: "ellipsis") }
                    .labelStyle(.iconOnly)
                    .buttonStyle(AttentionButtonStyle(tone: .plain, height: 40))
                    .accessibilityIdentifier("strip-actions")
            } else if let choice = entry.mainChoice {
                Button { take(choice, for: entry) } label: {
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
                take(choice, for: entry)
            } label: {
                Label(choice.title, systemImage: choice.symbol)
                if let subtitle = choice.subtitle { Text(subtitle) }
            }
        }
    }

    private func take(_ choice: AttentionChoice, for entry: Attention.Entry) {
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

    private func undo(_ undoable: AttentionDesk.Undoable) -> some View {
        StripLine(symbol: AttentionSymbol.calm, shade: .going, spoken: "Done") {
            Text(undoable.text).bold()
        } button: {
            Button { Task { await board.desk.undo() } } label: {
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
            showCard()
        } words: {
            Text(card.summary).bold()
            Text(card.outline).font(.subheadline).foregroundStyle(Shade.softWords)
        } button: {
            EmptyView()
        }
        .accessibilityIdentifier("thread-strip")
    }

    // MARK: - What stands in the way

    private var snoozed: (thread: ThreadSummary, until: Date)? {
        guard shell.profile.id == shell.model.activeProfileID, let decisions = board.decisions,
            let thread = shell.thread.flatMap({ board.thread($0.threadID) }),
            decisions.isSnoozed(thread, at: .now), let snooze = decisions.snoozes[thread.id]
        else { return nil }
        return (thread, snooze.until)
    }

    private func asleep(_ thread: ThreadSummary, until: Date) -> some View {
        StripLine(symbol: "moon.zzz.fill", spoken: "") {
            // The time is what one wants to know.
            ViewThatFits(in: .horizontal) {
                Text(Self.sleep(until: until))
                Text("Until \(until.wakeTime(from: .now))")
            }
            .bold()
        } button: {
            Button("Wake") { wake(thread) }
                .buttonStyle(AttentionButtonStyle(tone: .plain, height: 40))
        }
        .accessibilityIdentifier("strip-snoozed")
    }

    private static func sleep(until: Date) -> String { "Snoozed until \(until.wakeTime(from: .now))" }

    private func wake(_ thread: ThreadSummary) { Task { await board.perform(.wake, on: thread) } }

    private func reconnect() { shell.conversation.current?.reconnect() }

    private var cutOff: some View {
        StripLine(symbol: "wifi.exclamationmark", spoken: "") {
            Text("Connection lost").bold()
        } button: {
            Button("Try again", action: reconnect)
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

/// How each of them looks: a sign, a few words, and one button.
struct StripLine<Words: View, Trailing: View>: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let symbol: String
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
        symbol: String, shade: Shade = .words, spoken: String, action: (() -> Void)? = nil,
        @ViewBuilder words: () -> Words, @ViewBuilder button: () -> Trailing
    ) {
        self.symbol = symbol
        self.shade = shade
        self.spoken = spoken
        self.action = action
        self.words = words()
        self.button = button()
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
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
        .padding(.vertical, 8)
        .floats(in: shape)
        .accessibilityElement(children: .contain)
    }

    private var label: some View {
        HStack(spacing: 11) {
            Image(systemName: symbol).font(.title3).foregroundStyle(shade)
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
