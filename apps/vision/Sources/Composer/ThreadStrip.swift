import SwiftUI

/// What the thread wants from the person, in one line above the message box,
/// with the suggested answer on it. What stands in the way of the thread, such
/// as that it's snoozed, is said in the same place.
struct ThreadStrip: View {
    let shell: WebShell
    /// What waited for an answer here, to know which one to take back.
    @State private var known: Set<Attention.Entry.ID> = []

    private var board: ThreadBoard { shell.model.board }

    var body: some View {
        let entries = entries
        Group {
            if let undoable = board.desk.undoable, known.contains(undoable.entryID) {
                undo(undoable)
            } else if shell.conversation.current?.isCutOff == true {
                cutOff
            } else if let entry = entries.first {
                open(entry, count: entries.count)
            } else if let (thread, until) = snoozed {
                asleep(thread, until: until)
            } else if let card = shell.card, card.isOpen {
                leftOut(card)
            }
        }
        .onChange(of: entries.map(\.id), initial: true) { _, ids in known.formUnion(ids) }
    }

    /// What the thread's agent asks in the message box's place needs no line
    /// above it.
    private var entries: [Attention.Entry] {
        let isAsking = shell.ask != nil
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
            shell.show(entry)
        } words: {
            Text(entry.short ?? entry.text).fontWeight(.semibold)
            HStack(spacing: 4) {
                if let failure = board.desk.failure, failure.entryID == entry.id {
                    Text(failure.reason)
                } else {
                    TimelineView(.everyMinute) { time in
                        Text(count > 1 ? "\(count) open" : entry.standing(at: time.date))
                    }
                }
                Image(systemName: "chevron.forward").font(.caption2.bold())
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
        case .enterSecret, .readPlan, .answerQuestions, .write: shell.show(entry)
        }
    }

    private func undo(_ undoable: AttentionDesk.Undoable) -> some View {
        StripLine(symbol: AttentionSymbol.calm, shade: .going, spoken: "Done") {
            Text(undoable.text).fontWeight(.semibold)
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
            shell.composer.requestFocus(false)
            shell.isShowingCard = true
        } words: {
            Text(card.summary).fontWeight(.semibold)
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
            Text("Snoozed until \(until.wakeTime(from: .now))").fontWeight(.semibold)
        } button: {
            Button("Wake") { Task { await board.perform(.wake, on: thread) } }
                .buttonStyle(AttentionButtonStyle(tone: .plain, height: 40))
        }
        .accessibilityIdentifier("strip-snoozed")
    }

    private var cutOff: some View {
        StripLine(symbol: "wifi.exclamationmark", spoken: "") {
            Text("Connection lost").fontWeight(.semibold)
            Text("What’s here may be old").font(.subheadline).foregroundStyle(Shade.softWords)
        } button: {
            Button("Try again") { shell.conversation.current?.reconnect() }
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
        private static var height: Double { 44 }
    #endif
}

/// Tells where the line is, for the card to open from it.
struct ThreadDecisionAnchor: ViewModifier {
    let shell: WebShell

    func body(content: Content) -> some View {
        content.onGeometryChange(for: CGRect.self) {
            $0.frame(in: .global)
        } action: {
            shell.composer.cardFrame = $0
        }
    }
}

/// Lies behind the page, and opens the card where the line above the message
/// box is, which has no view controller of its own to open one from.
struct ThreadDecisionPlace: View {
    let shell: WebShell

    var body: some View {
        GeometryReader { proxy in
            let place = proxy.frame(in: .global)
            let line = shell.composer.cardFrame.offsetBy(dx: -place.minX, dy: -place.minY)
            Color.clear.modifier(
                ThreadDecisionPopover(shell: shell, anchor: .rect(.rect(line))))
        }
    }
}
