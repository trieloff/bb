import Foundation

/// What a call shows, as lines of a terminal.
extension TerminalText {
    /// A few lines of it for a small window, and whether the last ones matter most.
    static func excerpt(of call: AgentCall, _ content: CallContent?) -> (text: Self, isEnd: Bool) {
        let few = 24
        switch content?.body {
        case .command(let command):
            let end = Self(output: String(command.output.suffix(6000)), most: few).colouringJSON
            // Without output there's only the command to see.
            return end.lines.isEmpty
                ? (Self(prompt(command.command)).first(few), false) : (end.short, true)
        case .tool(let tool):
            let end = Self(output: String(tool.output.suffix(6000)), most: few).colouringJSON
            return end.lines.isEmpty ? (Self(arguments(tool)).first(few), false) : (end.short, true)
        case .diff(let diff): return (Self(changes(diff)).first(few), false)
        case .steps(let steps): return (Self(list(steps)).first(few), false)
        case .text(let text): return (Self(lines(of: text, .plain)).first(few), false)
        case nil: return (Self(call.detail.map { lines(of: $0, .dim) } ?? []).first(few), false)
        }
    }

    /// All there is, with what the agent thought first.
    static func whole(of call: AgentCall, _ content: CallContent?) -> Self {
        var parts = (content?.thoughts ?? []).map { thought in
            lines(of: thought, .dim).map { line in
                var line = line
                line.pieces.insert(Piece(text: "# ", style: .init(ink: .dim)), at: 0)
                return line
            }
        }
        switch content?.body {
        case .command(let command):
            parts += [prompt(command.command), Self(output: command.output).colouringJSON.lines, note(command.note)]
        case .tool(let tool):
            parts += [
                [Line([.init(text: tool.name, style: .init(ink: .bright, isBold: true))])],
                arguments(tool), Self(output: tool.output).colouringJSON.lines, note(tool.note),
            ]
        case .diff(let diff): parts += [detail(call), changes(diff)]
        case .steps(let steps): parts.append(list(steps))
        case .text(let text): parts.append(lines(of: text, .plain))
        case nil: parts.append(detail(call))
        }
        return Self(Array(parts.filter { !$0.isEmpty }.joined(separator: [Line("")])))
    }

    private static func detail(_ call: AgentCall) -> [Line] {
        call.detail.map { lines(of: $0, .dim) } ?? []
    }

    private static func note(_ note: String?) -> [Line] { note.map { [Line($0, .dim)] } ?? [] }

    private static func prompt(_ command: String) -> [Line] {
        command.trimmingCharacters(in: .newlines).components(separatedBy: .newlines).enumerated().map {
            let text = Piece(text: $1, style: .init(ink: .bright))
            return $0 == 0 ? Line([.init(text: "$ ", style: .init(ink: .green)), text]) : Line([text])
        }
    }

    private static func arguments(_ tool: ActivityBody.Tool) -> [Line] {
        (tool.detail.map { lines(of: $0, .plain) } ?? [])
            + tool.arguments.flatMap { argument in
                let value = Self(lines(of: argument.value, .plain)).colouringJSON.lines
                let name = Piece(text: "\(argument.name): ", style: .init(ink: .dim))
                guard let first = value.first else { return [Line([name])] }
                return [Line([name] + first.pieces)] + value.dropFirst()
            }
    }

    private static func list(_ steps: ActivityBody.Steps) -> [Line] {
        [steps.detail, steps.explanation].compactMap(\.self).flatMap { lines(of: $0, .dim) }
            + steps.steps.map { step in
                switch step.status {
                case .pending: Line("○ \(step.text)")
                case .active: Line("● \(step.text)", .bright)
                case .completed: Line("✓ \(step.text)", .dim)
                case .failed: Line("✗ \(step.text)", .red)
                }
            }
    }

    /// Without the names of the file, which are said elsewhere.
    static func changes(_ diff: CallBody.Diff) -> [Line] {
        var isInside = false
        let changes = diff.diff.trimmingCharacters(in: .newlines).components(separatedBy: .newlines)
            .compactMap { line -> Line? in
                if line.hasPrefix("@@") {
                    defer { isInside = true }
                    return isInside ? Line("⋯", .dim) : nil
                }
                // Some agents only send the lines themselves.
                if !isInside,
                    line.wholeMatch(of: /(diff|index|---|\+\+\+|new file|deleted file) .*/) != nil
                {
                    return nil
                }
                return switch line.first {
                case "+": Line(line, .green, mark: .added)
                case "-": Line(line, .red, mark: .removed)
                default: Line(line)
                }
            }
        let isEmpty = changes.allSatisfy { $0.pieces.allSatisfy(\.text.isEmpty) }
        let errors = diff.stderr.map { $0.isEmpty ? [] : lines(of: $0, .red) } ?? []
        return (isEmpty ? [] : changes) + errors
    }

    private func first(_ count: Int) -> Self { Self(Array(lines.prefix(count))).short }

    /// Nobody reads more of a line in a small window.
    private var short: Self {
        let most = 300
        return Self(
            lines.map { line in
                var line = line
                var left = most
                line.pieces = line.pieces.prefix { _ in left > 0 }.map { piece in
                    var piece = piece
                    piece.text = String(piece.text.prefix(left))
                    left -= piece.text.count
                    return piece
                }
                return line
            })
    }
}
