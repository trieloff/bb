import SwiftUI

/// Questions an agent stopped for. One alone is answered with a tap; several
/// go together once each has an answer.
struct InquiryQuestions: View {
    typealias Question = DecisionInbox.Inquiry.Question
    typealias Answer = DecisionInbox.Inquiry.Answer

    let questions: [Question]
    let isBusy: Bool
    /// Has something shown that needs more room.
    let present: (DecisionRequest) -> Void
    /// Answers whether they arrived.
    let send: ([String: Answer]) async -> Bool
    @State private var answers: [String: Answer] = [:]

    private var isSimple: Bool { questions.isSimple }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            ForEach(questions) { question in
                VStack(alignment: .leading, spacing: 10) {
                    Text(question.prompt)
                        .font(.subheadline.bold())
                        .fixedSize(horizontal: false, vertical: true)
                    FlowLayout {
                        ForEach(question.options) { option in
                            let isChosen = answer(to: question).selected.contains(option.value)
                            ChoiceButton(
                                title: option.title,
                                isProminent: isSimple ? option.isRecommended : isChosen,
                                // One that goes at once waits in its place, without becoming wider.
                                isChosen: isChosen && !isSimple, isBusy: isChosen && isSimple && isBusy
                            ) { choose(option, for: question) }
                            .accessibilityHint(hint(option))
                            .help(hint(option))
                        }
                        if question.allowFreeText { replyButton(question) }
                    }
                    if let text = answer(to: question).freeText { SettledLabel(text) }
                }
            }
            if !isSimple {
                Button("Send", systemImage: "arrow.up") { submit() }
                    .font(.subheadline)
                    .buttonStyle(.borderedProminent)
                    .disabled(!questions.areAnswered(by: answers))
            }
        }
        .labelStyle(.titleAndIcon)
        .disabled(isBusy)
    }

    @ViewBuilder
    private func replyButton(_ question: Question) -> some View {
        let reply = { present(.reply(question.prompt) { take($0, for: question) }) }
        if question.options.isEmpty {
            ChoiceButton(title: "Reply…", isProminent: true, action: reply)
        } else {
            Button("Reply…", action: reply)
                .font(.subheadline)
                .buttonStyle(.borderless)
                .padding(.horizontal, 8)
                .frame(minHeight: 36)
        }
    }

    private func answer(to question: Question) -> Answer { answers[question.id] ?? .init() }

    private func hint(_ option: Question.Option) -> String {
        [option.isRecommended ? "Recommended" : nil, option.description]
            .compactMap { $0 }.joined(separator: " · ")
    }

    private func choose(_ option: Question.Option, for question: Question) {
        var selected = question.multiSelect ? answer(to: question).selected : []
        if let index = selected.firstIndex(of: option.value) {
            selected.remove(at: index)
        } else {
            selected.append(option.value)
        }
        answers[question.id] = .init(selected: selected)
        if isSimple { submit() }
    }

    private func take(_ text: String, for question: Question) {
        answers[question.id] = .init(freeText: text)
        if questions.count == 1 { submit() }
    }

    private func submit() {
        Task {
            let isDone = await send(answers)
            // One tap sent it, so another has to start afresh.
            if !isDone, isSimple { answers = [:] }
        }
    }
}

extension [DecisionInbox.Inquiry.Question] {
    /// Whether one tap answers all there is.
    var isSimple: Bool { count == 1 && !self[0].multiSelect }

    func areAnswered(by answers: [String: DecisionInbox.Inquiry.Answer]) -> Bool {
        let answered = Set(answers.filter { !$0.value.isEmpty }.keys)
        return !answered.isEmpty
            && allSatisfy { $0.isRequired == false || answered.contains($0.id) }
    }
}
