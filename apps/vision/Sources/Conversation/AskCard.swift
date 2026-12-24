import SwiftUI

/// What the thread's agent stopped for, in the place of the message box: there
/// is nothing to write to it until it has its answer.
struct AskCard: View {
    let shell: WebShell
    let pending: Pending
    let ask: ThreadAsk

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            FittingScroll(limit: max(120, shell.composer.room * 0.4)) { content }
            if case .secrets(let secrets) = ask {
                FlowLayout {
                    ChoiceButton(title: "Enter…", isProminent: true) {
                        shell.request = .secrets(secrets, pending)
                    }
                    ChoiceButton(
                        title: "Decline", isBusy: pending.chosen[ask.id] == Pending.declining
                    ) { Task { await pending.decline(ask) } }
                    .accessibilityHint("Goes on without it")
                }
                .disabled(pending.isBusy(ask))
            }
            if !choices.isEmpty {
                FlowLayout {
                    ForEach(choices) { choice in
                        ChoiceButton(
                            title: choice.title, isProminent: choice.role == .main,
                            isBusy: pending.chosen[ask.id] == choice.id
                        ) { Task { await pending.choose(choice, for: ask) } }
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
        .floatsSolidly(in: .rect(cornerRadius: 26))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(name)
        .accessibilityIdentifier("ask")
        .onAppear { shell.composer.ended() }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Label(name, systemImage: symbol)
                .font(.subheadline.weight(.semibold))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(.orange)
            if let count = pending.asks?.count, count > 1 {
                Text("1 of \(count)").font(.footnote).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Group {
                switch ask {
                case .questions:
                    Button("Stop", systemImage: "stop.fill") { Task { await pending.stop() } }
                        .accessibilityHint("Ends the run instead of answering")
                case .plan(let ask):
                    Button("Read", systemImage: "arrow.up.left.and.arrow.down.right") {
                        shell.request = .text(ask.title, MessageText(ask.plan))
                    }
                case .approval, .secrets, .page: EmptyView()
                }
            }
            .font(.footnote.weight(.medium))
            .buttonStyle(.borderless)
            .disabled(pending.isBusy(ask))
        }
    }

    private var name: String {
        switch ask {
        case .questions(let ask): ask.questions.count == 1 ? "Question" : "Questions"
        case .approval: "Approval needed"
        case .plan: "Plan to review"
        case .secrets(let ask): ask.form.fields.count == 1 ? "Secret needed" : "Secrets needed"
        case .page: ""
        }
    }

    private var symbol: String {
        switch ask {
        case .questions, .page: "questionmark.bubble.fill"
        case .approval: "hand.raised.fill"
        case .plan: "list.bullet.clipboard.fill"
        case .secrets: "key.fill"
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
            InquiryQuestions(questions: inquiry.questions, isBusy: pending.isBusy(ask)) {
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
                    Text(path).font(.caption.monospaced()).foregroundStyle(.secondary)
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
                    .font(.footnote.monospaced())
                    .textSelection(.enabled)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.fill.tertiary, in: .rect(cornerRadius: 12))
            }
            if let text = ask.text {
                Text(text).font(.footnote.monospaced()).textSelection(.enabled)
            }
            ForEach(ask.details, id: \.self) { detail in
                Text(detail).font(.footnote).foregroundStyle(.secondary)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// As high as its content, until that has to scroll.
private struct FittingScroll<Content: View>: View {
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
