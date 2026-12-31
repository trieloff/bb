import SwiftUI

/// What an activity shows once it's open.
struct ActivityContent: View {
    let content: ActivityBody

    var body: some View {
        switch content {
        case .tool(let tool): ToolContent(tool: tool)
        case .steps(let steps): StepsContent(steps: steps)
        case .answers(let answers): AnswersContent(answers: answers)
        case .agents(let agents): AgentsContent(agents: agents)
        case .code(let text): LongCode(text: text)
        case .markdown(let text, let isQuiet): MessageTextView(text: text, isQuiet: isQuiet)
        }
    }
}

private struct FailureText: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View { Text(text).font(.footnote).foregroundStyle(.red).textSelection(.enabled) }
}

private struct SmallNote: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View { Text(text).font(.footnote).foregroundStyle(Shade.softWords) }
}

/// Lines of code or output. A long one starts out short.
struct LongCode: View {
    let lines: [String]
    @Environment(Conversation.self) private var conversation
    @State private var isWhole = false

    private static let few = 16
    /// More than anyone reads here, and as much as a view can take.
    private static let most = 2000

    init(text: String) { lines = TerminalText(output: text).plain.components(separatedBy: "\n") }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView(.horizontal) {
                Text(shown)
                    .font(.code(.footnote))
                    .textSelection(.enabled)
                    .fixedSize()
                    .padding(GalleryCard.margin)
            }
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            if lines.count > Self.few {
                Divider()
                Button(isWhole ? "Less" : "All \(lines.count) lines") {
                    conversation.willUnfold()
                    isWhole.toggle()
                }
                    .font(.footnote)
                    .buttonStyle(RoomyButtonStyle(height: 36))
                    .foregroundStyle(Shade.link)
                    .padding(.horizontal, GalleryCard.margin)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.fill.quaternary, in: GalleryCard.shape)
        .overlay(alignment: .topTrailing) {
            CopyButton(text: lines.joined(separator: "\n")).padding(2)
        }
        .comesIntoView(isWhole)
        .holdsRow(isWhole)
    }

    private var shown: AttributedString {
        let lines = Array(lines.prefix(isWhole ? Self.most : Self.few))
        let text = lines.joined(separator: "\n")
        guard text.utf16.count <= String.mostColoured else { return AttributedString(text) }
        let runs = zip(lines, PrintedJSON.runs(of: lines)).flatMap { line, runs in
            runs + [CodeRun(length: line.utf16.count + 1 - runs.reduce(0) { $0 + $1.length }, kind: .plain)]
        }
        return text.coloured(runs)
    }
}

private struct ToolContent: View {
    let tool: ActivityBody.Tool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let detail = tool.detail { MessageTextView(text: MessageText(detail), isQuiet: true) }
            ForEach(tool.arguments, id: \.self) { argument in
                VStack(alignment: .leading, spacing: 2) {
                    SmallNote(argument.name)
                    if argument.value.count > 200 || argument.value.contains("\n") {
                        LongCode(text: argument.value)
                    } else {
                        Text(argument.value).font(.code(.footnote)).textSelection(.enabled)
                    }
                }
            }
            if !tool.output.isEmpty { LongCode(text: tool.output) }
            if let note = tool.note { SmallNote(note) }
        }
    }
}

private struct StepsContent: View {
    let steps: ActivityBody.Steps

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let detail = steps.detail { MessageTextView(text: MessageText(detail), isQuiet: true) }
            if let explanation = steps.explanation { SmallNote(explanation) }
            ForEach(steps.steps, id: \.self) { step in
                Label {
                    Text(step.text)
                        .strikethrough(step.status == .completed, color: .secondary)
                        .foregroundStyle(step.status == .active ? Shade.words : .softWords)
                } icon: {
                    Image(systemName: symbol(step.status))
                        .foregroundStyle(step.status == .failed ? .red : .secondary)
                }
                .font(.subheadline)
                .accessibilityValue(step.status.rawValue)
            }
        }
    }

    private func symbol(_ status: ActivityBody.Steps.Step.Status) -> String {
        switch status {
        case .pending: "minus"
        case .active: "gearshape"
        case .completed: "checkmark"
        case .failed: "xmark"
        }
    }
}

private struct AnswersContent: View {
    let answers: ActivityBody.Answers

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(answers.items, id: \.self) { item in
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.question).foregroundStyle(Shade.softWords)
                    Text(item.answer ?? "Not answered")
                        .foregroundStyle(item.answer == nil ? Shade.softWords : .words)
                }
                .font(.subheadline)
            }
        }
    }
}

private struct AgentsContent: View {
    let agents: ActivityBody.Agents

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let detail = agents.detail { MessageTextView(text: MessageText(detail), isQuiet: true) }
            ForEach(Array(agents.phases.enumerated()), id: \.offset) { _, phase in
                VStack(alignment: .leading, spacing: 4) {
                    if !phase.title.isEmpty { Text(phase.title).font(.subheadline.bold()) }
                    ForEach(phase.agents) { agent in
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(agent.label)
                            Text(agent.state.replacing("_", with: " ")).foregroundStyle(Shade.softWords)
                            if let detail = agent.detail {
                                Text(detail).foregroundStyle(Shade.softWords).lineLimit(1)
                            }
                        }
                        .font(.footnote)
                    }
                }
            }
            if let error = agents.error { FailureText(error) }
        }
    }
}
