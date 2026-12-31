import SwiftUI

/// What a thread waits for, unfolded in its message box with all there is to
/// answer. It folds into the line it came from.
struct InboxPanel: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    let shell: WebShell
    /// All that waits in the thread.
    let entries: [Attention.Entry]
    let entry: Attention.Entry
    /// How high all is that's above a question's pictures, and all below them.
    @State private var wordsHeight = 0.0
    @State private var answersHeight = 0.0

    private static let gap = 12.0
    /// Below the last of it.
    private static let foot = 4.0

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
            header.padding(.horizontal, 16)
            FittingScroll(limit: limit) {
                VStack(alignment: .leading, spacing: Self.gap) {
                    VStack(alignment: .leading, spacing: Self.gap) { words }
                        .opensLinks(of: entry, shell: shell)
                        .onGeometryChange(for: Double.self) { $0.size.height } action: { wordsHeight = $0 }
                    if let question = entry.questionPictures {
                        FittedQuestionGallery(
                            question: question, start: wordsHeight + Self.gap,
                            end: limit - Self.gap - answersHeight - Self.foot, least: 60)
                    }
                    VStack(alignment: .leading, spacing: Self.gap) { answers }
                        .onGeometryChange(for: Double.self) { $0.size.height } action: { answersHeight = $0 }
                }
                .coordinateSpace(.named(FittedQuestionGallery.space))
                .padding(.horizontal, 16)
                .padding(.bottom, Self.foot)
            }
        }
        .padding(.top, 6)
        .padding(.bottom, 12)
        .foregroundStyle(Shade.words)
        .disabled(isDone)
        .opacity(isDone ? 0.45 : 1)
        .environment(\.isInPanel, true)
        // The rest is for the question, the names and what's below them.
        .environment(\.designHeight, designHeight)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(.contextMenuPreview, shape)
        .contextMenu { EntryActions(focus: focus, entry: entry, open: opening, hasField: hasField) }
        .restsRecordings(of: entry)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("panel")
    }

    private var shape: RoundedRectangle { .init(cornerRadius: BoxSize.radius, style: .continuous) }

    /// Pictures are there to be looked at, and get more of the room. In whole points: what's as
    /// high as a part of a pixel is rounded now up, now down, and the layout wouldn't end.
    private var limit: Double {
        let isHeard = entry.hasRecordings || entry.questionRecordings != nil
        let isPictured = entry.hasPictures || entry.questionPictures != nil || isHeard
        let usual = max(115, shell.room * (isPictured ? 0.6 : 0.45) - 70).rounded(.down)
        guard entry.questionPictures != nil || isHeard else { return usual }
        // A question's pictures leave all the rest in view, for which it may get higher. So it may
        // for recordings, to go back and forth between them.
        let needed = wordsHeight + answersHeight + Self.gap + Self.foot + (entry.questionPictures == nil ? 0 : Self.gap + 100)
        return max(usual, min(needed, shell.room * 0.8 - 70).rounded(.down))
    }

    private var designHeight: Double {
        entry.questionPictures == nil && !entry.hasRecordings ? min(max(140, limit - 165), 260) : 140
    }

    // MARK: - What it's about

    private var header: some View {
        HStack(spacing: 4) {
            Button(action: fold) {
                HStack(spacing: 9) {
                    Image(systemName: entry.kind.symbol).font(.title3)
                        .signed(in: entry.kind.shade)
                        .accessibilityLabel(entry.kind.spoken)
                    TimelineView(.everyMinute) { time in
                        Text(entry.standing(at: time.date)).lineLimit(1)
                            .accessibilityLabel(entry.spokenStanding(at: time.date))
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
        LinkedWords(entry.text, entry.links).font(.title3.bold()).lineLimit(4)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("panel-title")
        if entry.kind == .approval, let command = entry.detail {
            Text(command)
                .font(.code(.subheadline))
                .lineLimit(4)
                .fixedSize(horizontal: false, vertical: true)
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Shade.hollow, in: .rect(cornerRadius: 10))
            WholeCommand(command: command, lines: 4, margin: 10) { focus.sheet = .command(entry) }
        }
        if entry.kind == .stuck || entry.kind == .failed, let detail = entry.detail.flatMap(entry.detailLinks.trimming) {
            LinkedWords(detail.text, detail.links).foregroundStyle(Shade.softWords).lineLimit(6)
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
            QuestionForm(focus: focus, entry: entry, questions: form)
        } else {
            if let question = entry.questionRecordings { QuestionRecordings(board: model.board, question: question) }
            if entry.hasPictures || entry.hasRecordings {
                ShownAnswers(focus: focus, entry: entry, take: take)
            } else {
                choices
            }
            if hasReplyRow {
                ReplyRow(focus: focus, entry: entry, hasField: hasField)
            }
        }
    }

    /// What isn't an answer goes into the message box right below.
    private var hasField: Bool {
        entry.replyAction != nil && (!isHere || entry.replyAction != .ask)
    }

    /// Otherwise the menu goes along with the answers.
    private var hasReplyRow: Bool { hasField || entry.hasPictures || entry.hasRecordings }

    private var choices: some View {
        FlowLayout {
            ForEach(entry.choices.filter { $0.effect != .openThread || !isHere }) { choice in
                PanelChoice(choice: choice, hasShortcut: !isWritingPastStep) { take(choice) }
            }
            if !hasReplyRow { EntryMenu(focus: focus, entry: entry) }
        }
    }

    /// A next step can be large, so ⌘Return doesn't start one while it could be meant to
    /// send what's being written.
    private var isWritingPastStep: Bool {
        entry.actsFromMenu && (focus.isWriting || shell.composer.isEditing)
    }

    private func take(_ choice: AttentionChoice) {
        focus.take(choice, for: entry, on: model.board) { open($0) }
    }

    private func open(_ entry: Attention.Entry) { shell.open(threadID: entry.threadID) }
}

/// An answer in the panel, as wide as its words.
struct PanelChoice: View {
    let choice: AttentionChoice
    var hasShortcut = true
    let action: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        Button(action: action) {
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 7) {
                    if choice.swatch != nil {
                        Swatch(code: choice.swatch)
                    } else if choice.hasTellingSign {
                        Image(systemName: choice.symbol).imageScale(.small)
                    }
                    Text(choice.title).bold()
                }
                if let subtitle = choice.subtitle {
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
        .keyboardShortcut(choice.isMain && hasShortcut ? .init(.return, modifiers: .command) : nil)
        .accessibilityIdentifier("answer-\(choice.id)")
        .accessibilityHint(choice.isMain ? "Suggested" : "")
    }
}

extension EnvironmentValues {
    /// Whether answers are in the panel of a message box, which is white and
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
        .keepsFieldInView()
        .scrollBounceBehavior(.basedOnSize)
        .scrollClipDisabled(height <= limit)
        .frame(height: min(height, limit))
    }
}
