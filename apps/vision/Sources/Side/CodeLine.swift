import SwiftUI

/// A line of a file, or of what changed in one.
struct CodeLine: Identifiable, Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        case plain, added, removed
        /// What lies between two places isn't there.
        case gap
    }

    let id: Int
    /// Which one it is in the file.
    let number: Int?
    let kind: Kind
    let text: String

    /// Both of these are one character.
    private static func isEnd(_ character: Character) -> Bool {
        character == "\n" || character == "\r\n"
    }

    static func lines(of text: String) -> [CodeLine] {
        var lines = text.split(omittingEmptySubsequences: false, whereSeparator: isEnd)
        if lines.last?.isEmpty == true, lines.count > 1 { lines.removeLast() }
        return lines.enumerated().map { index, line in
            CodeLine(id: index + 1, number: index + 1, kind: .plain, text: String(line))
        }
    }

    /// Without the names of the file, which stand above them.
    static func lines(ofPatch patch: String) -> [CodeLine] {
        var lines: [CodeLine] = []
        var old = 0
        var new = 0
        /// How much of the place there still is to come.
        var left = (old: 0, new: 0)
        for line in patch.split(omittingEmptySubsequences: false, whereSeparator: isEnd) {
            let id = lines.count
            guard left.old > 0 || left.new > 0 else {
                if let place = line.prefixMatch(of: /@@ -(\d+)(?:,(\d+))? \+(\d+)(?:,(\d+))? @@/) {
                    old = Int(place.1) ?? 0
                    new = Int(place.3) ?? 0
                    left = (
                        place.2.map { Int($0) ?? 0 } ?? 1, place.4.map { Int($0) ?? 0 } ?? 1
                    )
                    if !lines.isEmpty || max(old, new) > 1 {
                        lines.append(.init(id: id, number: nil, kind: .gap, text: ""))
                    }
                }
                continue
            }
            let text = String(line.dropFirst())
            switch line.first {
            case "+":
                lines.append(.init(id: id, number: new, kind: .added, text: text))
                new += 1
                left.new -= 1
            case "-":
                lines.append(.init(id: id, number: old, kind: .removed, text: text))
                old += 1
                left.old -= 1
            case "\\": break
            default:
                lines.append(.init(id: id, number: new, kind: .plain, text: text))
                old += 1
                new += 1
                left.old -= 1
                left.new -= 1
            }
        }
        return lines
    }
}

/// Lines with their numbers, as wide as there's room.
struct CodeLines: View {
    let lines: [CodeLine]
    /// The file's, for what it's written in.
    let name: String
    /// Those a link is about, which it begins with.
    var marked: ClosedRange<Int>?
    @State private var runs: [CodeLine.ID: [CodeRun]] = [:]
    @ScaledMetric(relativeTo: .footnote) private var digit = 8.5

    var body: some View {
        ScrollViewReader { scroll in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(lines) { line in
                        CodeLineRow(
                            line: line, runs: runs[line.id] ?? [], width: width,
                            isMarked: line.number.map { marked?.contains($0) == true } ?? false)
                    }
                }
                .padding(.vertical, 8)
            }
            .task(id: lines) {
                let runs = await CodeReader.shared.runs(of: lines, name)
                if !Task.isCancelled { self.runs = runs }
            }
            .task(id: marked) {
                guard let first = marked?.lowerBound,
                    let line = lines.first(where: { $0.number == first })
                else { return }
                // Only once the lines before it have a height.
                try? await Task.sleep(for: .milliseconds(50))
                scroll.scrollTo(line.id, anchor: .init(x: 0, y: 0.3))
            }
        }
    }

    private var width: Double {
        let digits = String(lines.last { $0.number != nil }?.number ?? 1).count
        return digit * Double(max(digits, 2))
    }
}

private struct CodeLineRow: View {
    let line: CodeLine
    let runs: [CodeRun]
    let width: Double
    let isMarked: Bool

    var body: some View {
        if line.kind == .gap {
            Image(systemName: "ellipsis")
                .font(.footnote)
                .foregroundStyle(.tertiary)
                .frame(width: width, alignment: .trailing)
                .padding(.leading, 8)
                .padding(.vertical, 6)
                .accessibilityLabel("Lines left out")
        } else {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(line.number.map(String.init) ?? "")
                    .foregroundStyle(.tertiary)
                    .fixedSize()
                    .frame(width: width, alignment: .trailing)
                Text(sign).foregroundStyle(tint).frame(width: 8)
                Text(line.text.isEmpty ? " " : line.text.coloured(runs))
                    .foregroundStyle(Shade.words)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .font(.footnote.monospaced())
            #if os(visionOS)
                // Thin letters get lost on glass.
                .fontWeight(.medium)
            #endif
            .padding(.leading, 8)
            .padding(.trailing, 12)
            .padding(.vertical, 1)
            .background(ground)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(spoken)
        }
    }

    private var sign: String {
        switch line.kind {
        case .added: "+"
        case .removed: "−"
        default: ""
        }
    }

    private var tint: Shade { line.kind == .added ? .pullOpen : .alarming }

    private var ground: Shade {
        switch line.kind {
        case .added: Shade.pullOpen.opacity(0.12)
        case .removed: Shade.alarming.opacity(0.12)
        default: isMarked ? .linkGround : Shade(.clear)
        }
    }

    private var spoken: String {
        let place = line.number.map { "Line \($0)" } ?? ""
        return switch line.kind {
        case .added: "\(place), added: \(line.text)"
        case .removed: "\(place), removed: \(line.text)"
        default: "\(place): \(line.text)"
        }
    }
}
