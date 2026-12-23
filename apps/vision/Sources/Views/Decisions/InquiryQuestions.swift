import SwiftUI

/// Questions an agent stopped for. One alone is answered with a tap; several
/// go together once each has an answer.
struct InquiryQuestions: View {
    let board: ThreadBoard
    let inquiry: DecisionInbox.Inquiry
    let present: (DecisionRequest) -> Void
    @State private var answers: [String: DecisionInbox.Inquiry.Answer] = [:]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            ForEach(inquiry.questions) { question in
                VStack(alignment: .leading, spacing: 10) {
                    Text(question.prompt)
                        .font(.subheadline.weight(.semibold))
                        .fixedSize(horizontal: false, vertical: true)
                    FlowLayout {
                        ForEach(question.options) { option in
                            let isChosen = answer(to: question).selected.contains(option.value)
                            ChoiceButton(
                                title: option.title,
                                isProminent: inquiry.isSimple ? option.isRecommended : isChosen,
                                isChosen: isChosen
                            ) { choose(option, for: question) }
                            .accessibilityHint(hint(option))
                            .help(hint(option))
                        }
                        if question.allowFreeText {
                            Button("Reply…") {
                                present(.reply(question.prompt) { reply($0, to: question) })
                            }
                            .font(.subheadline)
                            .buttonStyle(.borderless)
                            .padding(.horizontal, 8)
                            .frame(minHeight: 36)
                        }
                    }
                    if let text = answer(to: question).freeText { SettledLabel(text) }
                }
            }
            if !inquiry.isSimple {
                Button("Send answers", systemImage: "arrow.up") { send() }
                    .font(.subheadline.weight(.medium))
                    .buttonStyle(.borderedProminent)
                    .disabled(inquiry.questions.contains { answer(to: $0).isEmpty })
            }
        }
        .labelStyle(.titleAndIcon)
        .disabled(board.deciding[inquiry.subject.id] != nil)
    }

    private func answer(
        to question: DecisionInbox.Inquiry.Question
    ) -> DecisionInbox.Inquiry.Answer {
        answers[question.id] ?? .init()
    }

    private func hint(_ option: DecisionInbox.Inquiry.Question.Option) -> String {
        [option.isRecommended ? "Recommended" : nil, option.description]
            .compactMap { $0 }.joined(separator: " · ")
    }

    private func choose(
        _ option: DecisionInbox.Inquiry.Question.Option,
        for question: DecisionInbox.Inquiry.Question
    ) {
        var selected = question.multiSelect ? answer(to: question).selected : []
        if let index = selected.firstIndex(of: option.value) {
            selected.remove(at: index)
        } else {
            selected.append(option.value)
        }
        answers[question.id] = .init(selected: selected)
        if inquiry.isSimple { send() }
    }

    private func reply(_ text: String, to question: DecisionInbox.Inquiry.Question) {
        answers[question.id] = .init(freeText: text)
        if inquiry.questions.count == 1 { send() }
    }

    private func send() {
        Task {
            let isDone = await board.decide(.answer(inquiry, with: answers))
            // One tap sent it, so another has to start afresh.
            if !isDone, inquiry.isSimple { answers = [:] }
        }
    }
}
