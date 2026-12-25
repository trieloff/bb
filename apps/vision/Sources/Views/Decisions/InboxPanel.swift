import SwiftUI

/// What a thread waits for, unfolded above its message box with all there is to
/// answer. It folds into the line it came from.
struct InboxPanel: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    let shell: WebShell
    /// All that waits in the thread.
    let entries: [Attention.Entry]
    let entry: Attention.Entry

    private var focus: InboxFocus { shell.inbox }
    private var isHere: Bool { entry.threadID == shell.thread?.threadID }
    private var isDone: Bool { place == nil }
    /// The thread on show doesn't need opening.
    private var opening: ((Attention.Entry) -> Void)? {
        if isHere { return nil }
        return { open($0) }
    }
    private var place: Int? { entries.firstIndex { $0.id == entry.id } }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            header
            FittingScroll(limit: max(115, shell.composer.room * 0.45 - 70)) {
                VStack(alignment: .leading, spacing: 12) {
                    words
                    answers
                }
                .padding(.bottom, 4)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 6)
        .padding(.bottom, 12)
        .foregroundStyle(Shade.words)
        .disabled(isDone)
        .opacity(isDone ? 0.45 : 1)
        .environment(\.isInPanel, true)
        .frame(maxWidth: .infinity, alignment: .leading)
        // By itself, or all in it had the shadow, too.
        .background { Color.clear.floatsSolidly(in: shape) }
        .contentShape(.contextMenuPreview, shape)
        .contextMenu { EntryActions(focus: focus, entry: entry, open: opening) }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("panel")
    }

    private var shape: RoundedRectangle { .init(cornerRadius: 24, style: .continuous) }

    // MARK: - What it's about

    private var header: some View {
        HStack(spacing: 4) {
            Button(action: fold) {
                HStack(spacing: 9) {
                    Image(systemName: entry.kind.symbol).font(.title3)
                        .foregroundStyle(entry.kind.shade)
                        .accessibilityLabel(entry.kind.spoken)
                    TimelineView(.everyMinute) { time in
                        Text(entry.standing(at: time.date)).lineLimit(1)
                    }
                    .foregroundStyle(Shade.softWords)
                    Spacer(minLength: 0)
                }
                .frame(minHeight: InboxSize.target)
                .contentShape(.rect)
                .accessibilityElement(children: .combine)
                .lightsUp(in: .rect(cornerRadius: 12))
            }
            .accessibilityHint("Folds it")
            .accessibilityIdentifier("fold")
            if entries.count > 1, let place {
                step("Back", "chevron.backward", to: place - 1)
                Text("\(place + 1) of \(entries.count)")
                    .monospacedDigit().foregroundStyle(Shade.softWords).fixedSize()
                    .accessibilityIdentifier("panel-place")
                step("Next", "chevron.forward", to: place + 1)
            }
            Button("Fold", systemImage: "chevron.down", action: fold)
                .buttonStyle(RoundButtonStyle(ground: .clear))
                .accessibilityHidden(true)
        }
        .buttonStyle(.plain)
    }

    private func step(_ title: String, _ symbol: String, to index: Int) -> some View {
        Button(title, systemImage: symbol) {
            guard let thread = shell.thread, entries.indices.contains(index) else { return }
            withAnimation(reducesMotion ? nil : .snappy) {
                focus.turn(to: entries[index], in: thread.threadID)
            }
        }
        .buttonStyle(RoundButtonStyle(ground: .clear))
        .disabled(!entries.indices.contains(index))
        .opacity(entries.indices.contains(index) ? 1 : 0.35)
    }

    private func fold() { withAnimation(reducesMotion ? nil : .snappy) { focus.fold() } }

    @ViewBuilder
    private var words: some View {
        Text(entry.text).font(.title3.bold()).lineLimit(4)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("panel-title")
        if entry.kind == .approval, let command = entry.detail {
            Text(command)
                .font(.callout.monospaced())
                .lineLimit(4)
                .fixedSize(horizontal: false, vertical: true)
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Shade.hollow, in: .rect(cornerRadius: 10))
            WholeCommand(command: command, lines: 4, margin: 10) { focus.sheet = .command(entry) }
        }
        if entry.kind == .stuck || entry.kind == .failed, let detail = entry.detail?.trimmed {
            Text(detail).foregroundStyle(Shade.softWords).lineLimit(6)
                .fixedSize(horizontal: false, vertical: true)
        }
        if let explanation = entry.wayElsewhere {
            Text(explanation).foregroundStyle(Shade.softWords)
        }
        if let failure = model.board.desk.failure, failure.entryID == entry.id {
            Label(failure.reason, systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(Shade.alarming)
        }
    }

    // MARK: - What to do about it

    @ViewBuilder
    private var answers: some View {
        if let form = entry.form {
            QuestionForm(focus: focus, entry: entry, questions: form, open: opening)
        } else {
            if entry.hasPictures {
                pictures
            } else if !entry.actsFromMenu {
                choices
            }
            if hasReplyRow {
                ReplyRow(focus: focus, entry: entry, open: opening, hasField: hasField)
            }
        }
    }

    /// What isn't an answer goes into the message box right below.
    private var hasField: Bool {
        entry.replyAction != nil && (!isHere || entry.replyAction != .ask)
    }

    /// Otherwise the menu goes along with the answers.
    private var hasReplyRow: Bool { hasField || entry.hasPictures || entry.actsFromMenu }

    private var pictures: some View {
        LazyVGrid(
            columns: Array(
                repeating: GridItem(
                    .flexible(maximum: 176), spacing: InboxSize.gap, alignment: .top),
                count: min(4, entry.options.count)), alignment: .leading, spacing: InboxSize.gap
        ) {
            ForEach(Array(entry.choices.enumerated()), id: \.element.id) { index, choice in
                PictureChoice(entry: entry, index: index, choice: choice) { take(choice) }
            }
        }
    }

    private var choices: some View {
        FlowLayout {
            ForEach(entry.choices.filter { $0.effect != .openThread || !isHere }) { choice in
                PanelChoice(choice: choice, says: says(choice)) { take(choice) }
            }
            if !hasReplyRow { EntryMenu(focus: focus, entry: entry, open: opening) }
        }
    }

    /// The second line of an answer, where it says more than what it does.
    private func says(_ choice: AttentionChoice) -> Bool {
        entry.kind == .question || entry.kind == .stuck
    }

    private func take(_ choice: AttentionChoice) {
        focus.take(choice, for: entry, on: model.board) { open($0) }
    }

    private func open(_ entry: Attention.Entry) { shell.open(threadID: entry.threadID) }
}

/// An answer in the panel, as wide as its words.
struct PanelChoice: View {
    let choice: AttentionChoice
    var says = true
    let action: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        Button(action: action) {
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 7) {
                    if choice.swatch != nil {
                        Swatch(code: choice.swatch)
                    } else if choice.symbol != "checkmark" {
                        Image(systemName: choice.symbol).imageScale(.small)
                    }
                    Text(choice.title).fontWeight(.semibold)
                }
                if says, let subtitle = choice.subtitle {
                    Text(subtitle).font(.subheadline)
                        .foregroundStyle(choice.isMain ? Shade(.white) : .softWords)
                }
            }
            .multilineTextAlignment(.leading)
            .foregroundStyle(choice.isMain ? Shade(.white) : .link)
            .padding(.horizontal, 15)
            .padding(.vertical, 8)
            .frame(minHeight: InboxSize.target)
            .background(choice.isMain ? .suggestion : Shade.hollow, in: shape)
            .contentShape(shape)
            .lightsUp(in: shape)
        }
        .buttonStyle(.plain)
        .keyboardShortcut(choice.isMain ? .init(.return, modifiers: .command) : nil)
        .accessibilityIdentifier("answer-\(choice.id)")
        .accessibilityHint(hint)
    }

    private var hint: String {
        [choice.isMain ? "Suggested" : nil, says ? nil : choice.subtitle]
            .compactMap(\.self).joined(separator: ". ")
    }
}

extension EnvironmentValues {
    /// Whether answers are in the panel above a message box, which is white and
    /// low, rather than under a card.
    @Entry var isInPanel = false
}

/// As high as its content, until that has to scroll.
struct FittingScroll<Content: View>: View {
    let limit: Double
    @ViewBuilder let content: Content
    @State private var height = 0.0

    var body: some View {
        ScrollView {
            content
                .frame(maxWidth: .infinity, alignment: .leading)
                .onGeometryChange(for: Double.self) { $0.size.height } action: { height = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollClipDisabled(height <= limit)
        .frame(height: min(height, limit))
    }
}

/// The same at the end of a page that has no message box to be above of, as
/// while it still loads or couldn't.
struct PanelLayer: View {
    let shell: WebShell
    /// Whether the box has had its time to come.
    @State private var isLate = false
    /// How much of it the keyboard covers. The page around makes no room for one,
    /// as bb's own sees to that itself.
    @State private var covered = 0.0
    @State private var bottom = 0.0

    private var hasBox: Bool { shell.composer.state != nil && shell.phase == .ready }

    var body: some View {
        ZStack(alignment: .bottom) {
            Color.clear.allowsHitTesting(false)
            if isLate, !hasBox, shell.inbox.unfolds {
                ThreadStrip(shell: shell)
                    .frame(maxWidth: PageConversation.measure)
                    .padding(20)
                    .padding(.bottom, covered)
            }
        }
        .onGeometryChange(for: Double.self) { $0.frame(in: .global).maxY } action: { bottom = $0 }
        #if os(iOS)
            .onReceive(
                NotificationCenter.default.publisher(
                    for: UIResponder.keyboardWillChangeFrameNotification)
            ) { note in
                let frame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect
                // One that floats doesn't end where the page does.
                withAnimation {
                    if let frame, frame.height > 0, frame.maxY >= bottom {
                        covered = max(0, bottom - frame.minY)
                    } else {
                        covered = 0
                    }
                }
            }
        #endif
        .task(id: hasBox ? nil : shell.path) {
            isLate = false
            guard !hasBox else { return }
            try? await Task.sleep(for: .seconds(2))
            isLate = !Task.isCancelled
        }
    }
}
