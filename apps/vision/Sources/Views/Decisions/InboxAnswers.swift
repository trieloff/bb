import SwiftUI

extension InboxFocus {
    /// Does what one of the answers says.
    func take(
        _ choice: AttentionChoice, for entry: Attention.Entry, on board: ThreadBoard,
        open: (Attention.Entry) -> Void
    ) {
        switch choice.effect {
        // What's ticked off stays in view for a moment.
        case .answer(let answer) where answer.action == .done && entry.kind == .loose:
            tick(entry, on: board)
        case .answer(let answer):
            // One that's stuck is asked what the field below says.
            let words = entry.suggestedWords.flatMap { _ in draft(of: entry).text?.trimmed }
            let given = answer.action == .ask ? words.flatMap(entry.reply) ?? answer : answer
            give(given, to: entry, saying: choice.receipt, on: board)
        case .enterSecret: sheet = .secret(entry)
        case .readPlan, .write: sheet = .plan(entry)
        case .openThread: open(entry)
        // They're on show below the card.
        case .answerQuestions: break
        }
    }
}

/// The answers below a card, one to a row, or as pictures side by side where
/// there's room for them.
struct Answers: View {
    @Environment(AppModel.self) private var model
    let focus: InboxFocus
    let entry: Attention.Entry
    let open: (Attention.Entry) -> Void
    @State private var width = 0.0

    var body: some View {
        let isWide = entry.hasPictures && width >= 400
        Group {
            if isWide {
                LazyVGrid(
                    columns: Array(
                        repeating: GridItem(.flexible(), spacing: InboxSize.gap, alignment: .top),
                        count: min(3, entry.options.count)),
                    spacing: InboxSize.gap
                ) {
                    ForEach(Array(entry.choices.enumerated()), id: \.element.id) { index, choice in
                        PictureChoice(entry: entry, index: index, choice: choice) { take(choice) }
                    }
                }
            } else {
                ForEach(Array(entry.choices.enumerated()), id: \.element.id) { index, choice in
                    ChoiceRow(choice: said(choice)) {
                        take(choice)
                    } picture: {
                        OptionPicture(entry: entry, index: index)
                    }
                    .keyboardShortcut(
                        choice.isMain && !focus.isWriting ? .init(.return, modifiers: .command) : nil)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .onGeometryChange(for: Double.self) { $0.size.width } action: { width = $0 }
    }

    /// With what it asks as the person has changed it.
    private func said(_ choice: AttentionChoice) -> AttentionChoice {
        guard entry.suggestedWords != nil, choice.isMain,
            let words = focus.draft(of: entry).text?.trimmed
        else { return choice }
        var choice = choice
        choice.subtitle = "“\(words)”"
        return choice
    }

    private func take(_ choice: AttentionChoice) {
        focus.take(choice, for: entry, on: model.board, open: open)
    }
}

/// The menu, a closer look at the pictures, and the person's own words.
struct ReplyRow: View {
    @Environment(AppModel.self) private var model
    let focus: InboxFocus
    let entry: Attention.Entry
    /// Nil where the thread is on show.
    let open: ((Attention.Entry) -> Void)?
    var hasField = true
    @FocusState private var isWriting: Bool

    var body: some View {
        HStack(alignment: .top, spacing: InboxSize.gap) {
            EntryMenu(focus: focus, entry: entry, open: open)
            if entry.hasPictures {
                Button("Look closer", systemImage: "arrow.up.left.and.arrow.down.right") {
                    let index = entry.options.firstIndex { $0.value == entry.recommended }
                    focus.sheet = .pictures(entry, index ?? 0)
                }
                .buttonStyle(RoundButtonStyle())
            }
            if hasField, entry.replyAction != nil {
                WordsField(
                    prompt: entry.replyPrompt, text: focus.words(for: entry), isWriting: $isWriting,
                    send: send)
            } else {
                Spacer(minLength: 0)
            }
        }
        .onChange(of: isWriting) { focus.isWriting = isWriting }
        .onDisappear { if isWriting { focus.isWriting = false } }
    }

    private func send() {
        let written = focus.words(for: entry).wrappedValue
        // What was said about single steps goes with it.
        let words =
            entry.kind == .plan
            ? PlanText(entry.detail ?? "").words(
                wishes: focus.draft(of: entry).wishes, more: written) : written
        guard let answer = words.flatMap(entry.reply) else { return }
        isWriting = false
        focus.give(
            answer, to: entry, saying: answer.action == .ask ? "Sent to \(entry.name)" : "Answer sent",
            on: model.board)
    }
}
