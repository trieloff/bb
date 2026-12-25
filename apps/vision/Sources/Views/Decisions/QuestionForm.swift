import SwiftUI

/// Several questions that want one answer, or one that takes several: each has
/// its turn, and then folds into a line that brings it back.
struct QuestionForm: View {
    typealias Question = Attention.Entry.Question

    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.isInPanel) private var isInPanel
    let focus: InboxFocus
    let entry: Attention.Entry
    let questions: [Question]
    let open: ((Attention.Entry) -> Void)?
    @FocusState private var isWriting: Bool

    private var draft: InboxDraft { focus.draft(of: entry) }

    var body: some View {
        let front = draft.front(of: questions)
        VStack(alignment: .leading, spacing: InboxSize.gap) {
            ForEach(questions) { question in
                if question.id == front?.id {
                    turn(question)
                } else if draft.finished.contains(question.id) {
                    line(question)
                }
            }
            if front == nil {
                sendButton
                EntryMenu(focus: focus, entry: entry, open: open)
            }
        }
        .onChange(of: isWriting) { focus.isWriting = isWriting }
    }

    private func change(_ change: (inout InboxDraft) -> Void) {
        withAnimation(reducesMotion ? nil : .snappy) { focus.change(entry, change) }
    }

    // MARK: - The one to answer now

    @ViewBuilder
    private func turn(_ question: Question) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            if let place = place(question) {
                Text(place).foregroundStyle(Shade.softWords)
            }
            // The card may have the first one as its title.
            if question.prompt != entry.text {
                Text(question.prompt).font(.title3.bold())
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
            }
        }
        .foregroundStyle(Shade.words)
        .padding(.horizontal, isInPanel ? 0 : 16)
        .padding(.top, isInPanel ? 0 : 6)
        if question.multiSelect {
            VStack(spacing: 0) {
                ForEach(question.options) { option in
                    checkRow(option, of: question)
                    if option.id != question.options.last?.id { Divider().padding(.leading, 52) }
                }
            }
            .background(paper, in: .rect(cornerRadius: 22, style: .continuous))
        } else if isInPanel {
            FlowLayout {
                ForEach(question.options) { option in
                    PanelChoice(choice: choice(option, of: question)) {
                        change { $0.pick(option.value, for: question) }
                    }
                }
            }
        } else {
            ForEach(question.options) { option in
                ChoiceRow(choice: choice(option, of: question)) {
                    change { $0.pick(option.value, for: question) }
                }
            }
        }
        nextButton(question)
        HStack(alignment: .top, spacing: InboxSize.gap) {
            EntryMenu(focus: focus, entry: entry, open: open)
            if question.allowFreeText {
                WordsField(
                    prompt: question.options.isEmpty ? "Your answer…" : "Something else…",
                    text: words(for: question), isWriting: $isWriting,
                    // Of several answers, words are only one more.
                    send: question.multiSelect ? nil : { goOn(from: question) })
            }
        }
    }

    private var paper: Shade { isInPanel ? .hollow : .paper }

    private func place(_ question: Question) -> String? {
        let number = questions.firstIndex(of: question).map { $0 + 1 } ?? 1
        let hint =
            question.multiSelect ? "choose any" : question.isRequired == false ? "optional" : nil
        if questions.count == 1 { return hint.map { $0.prefix(1).uppercased() + $0.dropFirst() } }
        return ["\(number) of \(questions.count)", hint].compactMap(\.self).joined(separator: ", ")
    }

    private func choice(
        _ option: Attention.Entry.Option, of question: Question
    ) -> AttentionChoice {
        let isChosen = draft.reply(to: question).selected.contains(option.value)
        return AttentionChoice(
            id: option.value, title: option.title,
            subtitle: option.description ?? (option.isSuggested ? "\(entry.name) suggests this" : nil),
            symbol: isChosen ? "checkmark.circle.fill" : "checkmark", swatch: option.title.colorCode,
            isMain: option.isSuggested, effect: .answerQuestions)
    }

    private func checkRow(
        _ option: Attention.Entry.Option, of question: Question
    ) -> some View {
        let isChosen = draft.reply(to: question).selected.contains(option.value)
        return Button {
            change { $0.pick(option.value, for: question) }
        } label: {
            HStack(spacing: 14) {
                Image(systemName: isChosen ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(isChosen ? Shade.link : .softWords)
                    .contentTransition(.symbolEffect(.replace))
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 7) {
                        Swatch(code: option.title.colorCode)
                        Text(option.title)
                    }
                    if let more = option.description ?? (option.isSuggested ? "Suggested" : nil) {
                        Text(more).font(.subheadline).foregroundStyle(Shade.softWords)
                    }
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .foregroundStyle(Shade.words)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(minHeight: InboxSize.target + 10)
            .contentShape(.rect)
            .lightsUp(in: .rect(cornerRadius: 16))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(.isToggle)
        .accessibilityValue(isChosen ? "1" : "0")
        .accessibilityIdentifier("answer-\(option.value)")
    }

    private func words(for question: Question) -> Binding<String> {
        Binding {
            draft.reply(to: question).freeText ?? ""
        } set: { text in
            focus.change(entry) { $0.write(text, for: question) }
        }
    }

    @ViewBuilder
    private func nextButton(_ question: Question) -> some View {
        let isSkipped = question.isRequired == false && draft.reply(to: question).isEmpty
        // Without it, a tap on an option goes on by itself.
        if question.multiSelect || isSkipped {
            WideButton(title: questions.count == 1 ? "Send" : isSkipped ? "Skip this one" : "Next") {
                goOn(from: question)
            }
            .disabled(!draft.canFinish(question))
            .accessibilityIdentifier("next-question")
        }
    }

    private func goOn(from question: Question) {
        isWriting = false
        if questions.count == 1 { send() } else { change { $0.finish(question) } }
    }

    // MARK: - Those that are done

    private func line(_ question: Question) -> some View {
        let reply = draft.reply(to: question)
        let chosen = question.options.filter { reply.selected.contains($0.value) }.map(\.title)
        let answer = (chosen + [reply.freeText?.trimmed].compactMap(\.self)).joined(separator: ", ")
        return Button {
            change { $0.reopened = question.id }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: answer.isEmpty ? "minus.circle" : "checkmark.circle.fill")
                    .foregroundStyle(answer.isEmpty ? Shade.softWords : .going)
                    .accessibilityHidden(true)
                Text(question.prompt).foregroundStyle(Shade.softWords).lineLimit(1)
                Spacer(minLength: 8)
                Text(answer.isEmpty ? "Skipped" : answer)
                    .fontWeight(.semibold)
                    .lineLimit(1)
                    .layoutPriority(1)
                Image(systemName: "pencil").foregroundStyle(Shade.link).accessibilityHidden(true)
            }
            .foregroundStyle(Shade.words)
            .padding(.horizontal, 16)
            .frame(minHeight: InboxSize.target + 6)
            .background(paper, in: .rect(cornerRadius: 18, style: .continuous))
            .contentShape(.rect(cornerRadius: 18))
            .lightsUp(in: .rect(cornerRadius: 18))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Changes the answer")
        .accessibilityIdentifier("answered-\(question.id)")
    }

    private var sendButton: some View {
        let count = draft.answers(to: questions).count
        return WideButton(title: count == 1 ? "Send 1 answer" : "Send \(count) answers", action: send)
            .disabled(count == 0)
            .accessibilityIdentifier("send-answers")
    }

    private func send() {
        let answers = draft.answers(to: questions)
        guard !answers.isEmpty else { return }
        focus.give(
            entry.answer(answers), to: entry,
            saying: answers.count == 1 ? "Answer sent" : "\(answers.count) answers sent",
            on: model.board)
    }
}

/// The one thing to do next, as wide as the card it's about.
struct WideButton: View {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.isInPanel) private var isInPanel
    let title: String
    var isMain = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.headline)
                .padding(.horizontal, 20)
                .frame(
                    maxWidth: isInPanel ? nil : .infinity,
                    minHeight: isInPanel ? InboxSize.target : max(52, InboxSize.target))
                .foregroundStyle(!isEnabled ? .softWords : isMain ? Shade(.white) : .link)
                .background(!isEnabled ? .hollow : isMain ? .suggestion : Shade.paper, in: .capsule)
                .contentShape(.capsule)
                .lightsUp(in: .capsule)
        }
        .buttonStyle(.plain)
        .keyboardShortcut(isMain ? .init(.return, modifiers: .command) : nil)
    }
}
