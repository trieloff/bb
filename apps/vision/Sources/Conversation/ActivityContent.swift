import SwiftUI

/// What an activity shows once it's open.
struct ActivityContent: View {
    let content: ActivityBody

    var body: some View {
        switch content {
        case .command(let command): CommandContent(command: command)
        case .tool(let tool): ToolContent(tool: tool)
        case .diff(let diff): DiffContent(diff: diff)
        case .picture(let picture): view(of: picture)
        case .steps(let steps): StepsContent(steps: steps)
        case .answers(let answers): AnswersContent(answers: answers)
        case .agents(let agents): AgentsContent(agents: agents)
        case .code(let text): LongCode(lines: LongCode.lines(of: text))
        case .markdown(let text, let isQuiet): MessageTextView(text: text, isQuiet: isQuiet)
        }
    }

    @ViewBuilder
    private func view(of picture: ActivityBody.Picture) -> some View {
        if let path = picture.path {
            ConversationPicture(source: path, label: (path as NSString).lastPathComponent)
        }
        if let error = picture.error { FailureText(error) }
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
    var body: some View { Text(text).font(.footnote).foregroundStyle(.secondary) }
}

/// Lines of code or output. A long one starts out short.
struct LongCode: View {
    struct Line: Equatable {
        enum Kind { case plain, added, removed, place }
        let text: String
        var kind = Kind.plain
    }

    let lines: [Line]
    @Environment(Conversation.self) private var conversation
    @State private var isWhole = false

    private static let few = 16
    /// More than anyone reads here, and as much as a view can take.
    private static let most = 2000

    static func lines(of text: String) -> [Line] {
        text.replacing(/\u{1B}\[[0-9;?]*[A-Za-z]/, with: "")
            .trimmingCharacters(in: .newlines)
            .components(separatedBy: .newlines).map { Line(text: $0) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView(.horizontal) {
                Text(shown)
                    .font(.footnote.monospaced())
                    .textSelection(.enabled)
                    .fixedSize()
                    .padding(12)
            }
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            if lines.count > Self.few {
                Divider()
                Button(isWhole ? "Show less" : "Show all \(lines.count) lines") {
                    conversation.willUnfold()
                    isWhole.toggle()
                }
                    .font(.footnote)
                    .buttonStyle(.plain)
                    .foregroundStyle(.tint)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 36)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.fill.quaternary, in: .rect(cornerRadius: 12))
        .overlay(alignment: .topTrailing) {
            CopyButton(text: lines.map(\.text).joined(separator: "\n")).padding(2)
        }
    }

    private var shown: AttributedString {
        let lines = lines.prefix(isWhole ? Self.most : Self.few)
        return lines.enumerated().reduce(into: AttributedString()) { text, line in
            if line.offset > 0 { text += AttributedString("\n") }
            var part = AttributedString(line.element.text.isEmpty ? " " : line.element.text)
            switch line.element.kind {
            case .plain: break
            case .added:
                part.foregroundColor = .green
                part.backgroundColor = .green.opacity(0.12)
            case .removed:
                part.foregroundColor = .red
                part.backgroundColor = .red.opacity(0.12)
            case .place: part.foregroundColor = .secondary
            }
            text += part
        }
    }
}

private struct CommandContent: View {
    let command: ActivityBody.Command

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            LongCode(lines: LongCode.lines(of: "$ " + command.command))
            if !command.output.isEmpty { LongCode(lines: LongCode.lines(of: command.output)) }
            if let code = command.exitCode, code != 0 { FailureText("Exit code \(code)") }
            if let note = command.note { SmallNote(note) }
        }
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
                        LongCode(lines: LongCode.lines(of: argument.value))
                    } else {
                        Text(argument.value).font(.footnote.monospaced()).textSelection(.enabled)
                    }
                }
            }
            if !tool.output.isEmpty { LongCode(lines: LongCode.lines(of: tool.output)) }
            if let note = tool.note { SmallNote(note) }
        }
    }
}

private struct DiffContent: View {
    let diff: ActivityBody.Diff

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if !diff.diff.isEmpty { LongCode(lines: Self.lines(of: diff.diff)) }
            if let stderr = diff.stderr, !stderr.isEmpty { FailureText(stderr) }
        }
    }

    /// Without the names of the file, which the line above has.
    static func lines(of diff: String) -> [LongCode.Line] {
        var isInside = false
        return LongCode.lines(of: diff).compactMap { line in
            if line.text.hasPrefix("@@") {
                defer { isInside = true }
                return isInside ? .init(text: "⋯", kind: .place) : nil
            }
            guard isInside else {
                // Some agents only send the lines themselves.
                return line.text.wholeMatch(of: /(diff|index|---|\+\+\+|new file|deleted file) .*/) == nil
                    ? marked(line) : nil
            }
            return marked(line)
        }
    }

    private static func marked(_ line: LongCode.Line) -> LongCode.Line {
        switch line.text.first {
        case "+": .init(text: line.text, kind: .added)
        case "-": .init(text: line.text, kind: .removed)
        default: line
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
                        .foregroundStyle(step.status == .active ? .primary : .secondary)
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
        case .pending: "circle"
        case .active: "circle.dotted"
        case .completed: "checkmark.circle.fill"
        case .failed: "xmark.circle.fill"
        }
    }
}

private struct AnswersContent: View {
    let answers: ActivityBody.Answers

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(answers.items, id: \.self) { item in
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.question).foregroundStyle(.secondary)
                    Text(item.answer ?? "Not answered")
                        .foregroundStyle(item.answer == nil ? .tertiary : .primary)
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
                    if !phase.title.isEmpty { Text(phase.title).font(.subheadline.weight(.medium)) }
                    ForEach(phase.agents) { agent in
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(agent.label)
                            Text(agent.state.replacing("_", with: " ")).foregroundStyle(.secondary)
                            if let detail = agent.detail {
                                Text(detail).foregroundStyle(.tertiary).lineLimit(1)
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
