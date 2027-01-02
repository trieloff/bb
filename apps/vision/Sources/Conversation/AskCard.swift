import SwiftUI

/// What the thread's agent stopped for, in the message box instead of
/// the message: there is nothing to write to it until it has its answer.
struct AskCard: View {
    let shell: WebShell
    let pending: Pending
    let ask: ThreadAsk

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // A question is its own headline.
            if !isQuestion { header }
            FittingScroll(limit: max(120, shell.room * 0.4)) { content }
            if case .secrets(let secrets) = ask {
                FlowLayout {
                    ChoiceButton(.enterKey, isBusy: pending.chosen[ask.id] == Pending.entering) {
                        shell.request = .secrets(secrets, pending)
                    }
                    ChoiceButton(
                        .skip, isBusy: pending.chosen[ask.id] == Pending.declining
                    ) { Task { await pending.decline(ask) } }
                    .accessibilityHint("Goes on without it")
                }
                .disabled(pending.isBusy(ask))
            }
            if !choices.isEmpty {
                FlowLayout {
                    ForEach(choices) { choice in
                        ChoiceButton(
                            choice.words(forPlan: isPlan), isBusy: pending.chosen[ask.id] == choice.id
                        ) { choose(choice) }
                    }
                }
                .disabled(pending.isBusy(ask))
            }
            if let failure = pending.failure {
                Label(failure, systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote)
                    .foregroundStyle(.red)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .sizesDecisions()
        .accessibilityElement(children: .contain)
        .accessibilityLabel(name)
        .accessibilityIdentifier("ask")
        .onAppear { shell.composer.ended() }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Label {
                Text(name)
            } icon: {
                Image(systemName: kind.symbol).signed(in: kind.shade)
            }
            .font(.subheadline.bold())
            if let place { Text(place).font(.footnote).foregroundStyle(Shade.softWords) }
            Spacer(minLength: 0)
            Group {
                switch ask {
                case .plan(let ask):
                    Button("Read", systemImage: "arrow.up.left.and.arrow.down.right") {
                        guard let conversation = shell.conversation.current else { return }
                        shell.request = .text(ask.title, MessageText(ask.plan), shell.model, conversation)
                    }
                case .questions, .approval, .secrets, .page: EmptyView()
                }
            }
            .font(.footnote)
            .buttonStyle(.borderless)
            .disabled(pending.isBusy(ask))
        }
    }

    private var isQuestion: Bool { if case .questions = ask { true } else { false } }

    /// Which it is, if there are more.
    private var place: String? { pending.asks.flatMap { $0.count > 1 ? "1 of \($0.count)" : nil } }

    private var name: String {
        switch ask {
        case .questions(let ask): ask.questions.count == 1 ? "Question" : "Questions"
        case .approval: "Approval"
        case .plan: "Plan"
        case .secrets(let ask): ask.form.fields.count == 1 ? "Key" : "Keys"
        case .page: ""
        }
    }

    private var kind: Attention.Entry.Kind {
        switch ask {
        case .questions, .page: .question
        case .approval: .approval
        case .plan: .plan
        case .secrets: .secret
        }
    }

    private var isPlan: Bool { if case .plan = ask { true } else { false } }

    private func choose(_ choice: ThreadAsk.Choice) {
        if case .plan(let plan) = ask, choice.decision == .deny, let thread = shell.thread {
            change(plan, in: thread)
        } else {
            Task { await pending.choose(choice, for: ask) }
        }
    }

    /// Asks what should be different, as the Inbox does, before the plan goes back.
    private func change(_ plan: ThreadAsk.Plan, in thread: ThreadReference) {
        let board = shell.model.board
        let entry =
            shell.waiting.first { $0.source == .interaction(id: plan.id) }
            ?? ThreadAsk.entry(for: plan, in: thread, called: board.title(of: thread) ?? "Thread")
        shell.request = .plan(entry, shell.inbox, shell.model) { [pending, ask] answer in
            guard
                let choice = plan.choices.first(where: { ($0.decision == .deny) == (answer.action == .deny) })
            else { return }
            Task { await pending.choose(choice, for: ask, saying: answer.text) }
        }
    }

    private var choices: [ThreadAsk.Choice] {
        switch ask {
        case .approval(let ask): ask.choices
        case .plan(let ask): ask.choices
        case .questions, .secrets, .page: []
        }
    }

    @ViewBuilder
    private var content: some View {
        switch ask {
        case .questions(let inquiry):
            InquiryQuestions(
                questions: inquiry.questions, isBusy: pending.isBusy(ask), place: place,
                stop: inquiry.isDeclinable ? nil : { Task { await pending.stop() } },
                skip: inquiry.isDeclinable ? { Task { await pending.decline(ask) } } : nil
            ) {
                shell.request = $0
            } send: {
                await pending.answer(ask, with: $0)
            }
            .id(inquiry.id)
        case .approval(let ask): ApprovalContent(ask: ask)
        case .plan(let ask):
            VStack(alignment: .leading, spacing: 10) {
                Text(ask.title).font(.headline)
                MessageTextView(text: MessageText(ask.plan))
                if let path = ask.path {
                    Text(path).font(.code(.caption)).foregroundStyle(Shade.softWords)
                }
            }
        case .secrets(let ask): SecretsContent(form: ask.form)
        case .page: EmptyView()
        }
    }
}

private struct ApprovalContent: View {
    let ask: ThreadAsk.Approval

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(ask.title).font(.headline)
            if let headline = ask.headline { Text(headline).font(.subheadline) }
            if let command = ask.command {
                Text(command)
                    .font(.code(.footnote))
                    .textSelection(.enabled)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.fill.tertiary, in: .rect(cornerRadius: 12))
            }
            if let text = ask.text {
                Text(text).font(.code(.footnote)).textSelection(.enabled)
            }
            ForEach(ask.details, id: \.self) { detail in
                Text(detail).font(.footnote).foregroundStyle(Shade.softWords)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}
