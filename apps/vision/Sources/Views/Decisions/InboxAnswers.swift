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

/// The answers below a card, one to a row, or the designs or recordings to choose from.
struct Answers: View {
    @Environment(AppModel.self) private var model
    let focus: InboxFocus
    let entry: Attention.Entry
    let open: (Attention.Entry) -> Void

    var body: some View {
        if entry.hasPictures || entry.hasRecordings {
            ShownAnswers(focus: focus, entry: entry, take: take)
        } else if entry.kind == .ready || entry.kind == .loose {
            StepButtons(choices: entry.choices, hasShortcut: !focus.isWriting, take: take)
        } else {
            ForEach(entry.choices) { choice in
                ChoiceRow(choice: choice) { take(choice) }
                    .keyboardShortcut(
                        choice.isMain && !focus.isWriting ? .init(.return, modifiers: .command) : nil)
            }
            .frame(maxWidth: .infinity)
        }
    }

    private func take(_ choice: AttentionChoice) {
        focus.take(choice, for: entry, on: model.board, open: open)
    }
}

/// Whether to take a next step: two buttons of one size, side by side where they fit.
private struct StepButtons: View {
    let choices: [AttentionChoice]
    let hasShortcut: Bool
    let take: (AttentionChoice) -> Void

    var body: some View {
        ViewThatFits(in: .horizontal) {
            // The suggested one is at the end, as in the system's dialogs.
            HStack(spacing: InboxSize.gap) { buttons(ways.reversed()) }
            VStack(spacing: InboxSize.gap) { buttons(ways) }
        }
    }

    /// The card itself opens the thread.
    private var ways: [AttentionChoice] { choices.filter { $0.effect != .openThread } }

    private func buttons(_ choices: [AttentionChoice]) -> some View {
        ForEach(choices) { choice in
            WideButton(title: choice.title, isMain: choice.isMain, hasShortcut: hasShortcut) {
                take(choice)
            }
            .accessibilityIdentifier("answer-\(choice.id)")
        }
    }
}

/// The menu and the person's own words.
struct ReplyRow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.isInBar) private var isInBar
    let focus: InboxFocus
    let entry: Attention.Entry
    var hasField = true
    @FocusState private var isWriting: Bool

    var body: some View {
        HStack(alignment: isInBar ? .bottom : .top, spacing: InboxSize.gap) {
            EntryMenu(focus: focus, entry: entry)
            if hasField, entry.replyAction != nil {
                WordsField(
                    prompt: entry.replyPrompt, text: focus.words(for: entry), isWriting: $isWriting,
                    canBeEmpty: hasDrawn, send: send)
            } else {
                Spacer(minLength: 0)
            }
        }
        .onChange(of: isWriting) { focus.isWriting = isWriting }
        .onDisappear { if isWriting { focus.isWriting = false } }
    }

    /// That alone says something.
    private var hasDrawn: Bool { model.board.designs.hasSketches(for: entry) }

    private func send() {
        let written = focus.words(for: entry).wrappedValue
        // What was said about single steps goes with it.
        let words =
            entry.kind == .plan
            ? PlanText(entry.detail ?? "").words(
                wishes: focus.draft(of: entry).wishes, more: written) : written
        guard let answer = words.flatMap(entry.reply) ?? (hasDrawn ? entry.act(.answer) : nil) else { return }
        isWriting = false
        focus.give(
            answer, to: entry, saying: answer.action == .ask ? "Sent to \(entry.name)" : "Sent",
            on: model.board)
    }
}
