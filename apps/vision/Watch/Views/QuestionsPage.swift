import SwiftUI

/// Several questions that want one answer, or one that takes several.
struct QuestionsPage: View {
    @Environment(WristDesk.self) private var desk
    @Environment(\.dismiss) private var dismiss
    let entry: Attention.Entry
    @State private var replies: [String: AttentionAnswer.Reply] = [:]

    var body: some View {
        let questions = entry.form ?? []
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(questions) { question in
                    Text(question.prompt).wristFont(.title).padding(.top, 4)
                    ForEach(question.options) { option(question, $0) }
                    if question.allowFreeText { ownWords(question) }
                }
                Button {
                    let answer = entry.answer(replies.filter { !$0.value.isEmpty })
                    Task { await desk.give(answer, to: entry, saying: "Sent") }
                    dismiss()
                } label: {
                    WristLabel(title: "Send", symbol: "paperplane.fill")
                }
                .wristButton(isMain: true)
                .disabled(!isComplete(questions))
                .accessibilityIdentifier("send")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .navigationTitle(entry.name)
        .coloursBesideBars(of: entry.asker.colours)
    }

    private func isComplete(_ questions: [Attention.Entry.Question]) -> Bool {
        let given = questions.filter { !(replies[$0.id] ?? .init()).isEmpty }
        return !given.isEmpty
            && questions.allSatisfy { $0.isRequired == false || !(replies[$0.id] ?? .init()).isEmpty }
    }

    private func option(
        _ question: Attention.Entry.Question, _ option: Attention.Entry.Option
    ) -> some View {
        let isChosen = replies[question.id]?.selected.contains(option.value) == true
        return Button {
            var reply = replies[question.id] ?? .init()
            if isChosen {
                reply.selected.removeAll { $0 == option.value }
            } else if question.multiSelect {
                reply.selected.append(option.value)
            } else {
                reply = .init(selected: [option.value])
            }
            replies[question.id] = reply
        } label: {
            HStack(spacing: 7) {
                Image(systemName: isChosen ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(isChosen ? Shade.going : .softWords)
                    .accessibilityHidden(true)
                Text(option.title).wristFont(.body).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .frame(minHeight: 28)
        }
        .wristButton()
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }

    private func ownWords(_ question: Attention.Entry.Question) -> some View {
        let words = replies[question.id]?.freeText
        return SayLink(
            name: entry.name, title: words ?? "Say it",
            symbol: words == nil ? "microphone.fill" : "text.quote"
        ) { said in
            var reply = replies[question.id] ?? .init()
            reply.freeText = said.trimmed
            // One's own words stand in the place of the one choice.
            if !question.multiSelect, said.trimmed != nil { reply.selected = [] }
            replies[question.id] = reply
        }
    }
}
