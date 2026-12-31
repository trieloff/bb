import Foundation

/// The JSON in what a program printed. Each line is read by itself, as no string or number
/// goes on in the next: so other lines may stand between, and it may be cut off anywhere.
enum PrintedJSON {
    /// More takes longer than one cares to wait for some colour.
    private static let most = 400_000

    /// What the pieces of each line are. Nothing for a line without JSON, and what comes
    /// after the last piece is something else.
    static func runs(of lines: [String]) -> [[CodeRun]] {
        guard lines.reduce(0, { $0 + $1.utf16.count }) <= most else { return lines.map { _ in [] } }
        var goesOn = false
        return lines.enumerated().map { index, text in
            let line = read(text, isFirst: index == 0, isInside: goesOn)
            goesOn = line?.goesOn ?? false
            return line?.runs ?? []
        }
    }

    private static func read(_ text: String, isFirst: Bool, isInside: Bool) -> Line? {
        let line = Line(text[...])
        if line.isSure || line.isWhole && (isInside || line.isItem) { return line }
        // Of a long output there's only the end, which may begin within a string.
        if isFirst, case let line = Line(text[...], isInString: true), line.isWhole, line.isSure { return line }
        // After the time and the like in a log.
        guard let start = text.firstRange(of: "{\"")?.lowerBound else { return nil }
        let object = Line(text[start...], after: text[..<start])
        return object.hasKey ? object : nil
    }

    private struct Line {
        private enum Word { case object, list, end, comma, colon, string, value }

        private(set) var runs: [CodeRun] = []
        /// Whether there's nothing else in it.
        private(set) var isWhole = true
        private(set) var hasKey = false
        private var hasBracket = false
        private var words: [Word] = []

        /// Quotes and numbers alone are in other texts, too.
        var isSure: Bool { hasKey || isWhole && hasBracket }
        /// One of a list that has a line for each.
        var isItem: Bool { words == [.string, .comma] || words == [.value, .comma] }
        /// Whether a value alone in the next line belongs to it.
        var goesOn: Bool { isWhole && [.list, .comma, .colon].contains(words.last) }

        init(_ text: Substring, after other: Substring = "", isInString: Bool = false) {
            add(other.utf16.count, .plain)
            var rest = text.unicodeScalars
            if isInString { isWhole = readString(&rest) }
            while isWhole, let next = rest.first { isWhole = read(next, &rest) }
        }

        /// Whether what's next can be there in JSON.
        private mutating func read(_ next: Unicode.Scalar, _ rest: inout Substring.UnicodeScalarView) -> Bool {
            let last = words.last
            let isValueNext = [nil, .list, .comma, .colon].contains(last)
            switch next {
            case " ", "\t": return take(1, .plain, &rest)
            // Some programs print one list right after the other.
            case "{", "[":
                hasBracket = true
                return (isValueNext || last == .end) && take(1, .plain, &rest, next == "{" ? .object : .list)
            case "}", "]":
                hasBracket = true
                return last != .comma && last != .colon && take(1, .plain, &rest, .end)
            case ",":
                return [nil, .end, .string, .value].contains(last) && take(1, .plain, &rest, .comma)
            case ":":
                guard last == .string, let key = runs.lastIndex(where: { $0.kind == .string }) else { return false }
                // Green as GitHub has them: in one long line they'd be hard to tell from values in blue.
                runs[key] = .init(length: runs[key].length, kind: .tag)
                hasKey = true
                return take(1, .plain, &rest, .colon)
            case "\"":
                guard isValueNext || last == .object else { return false }
                rest.removeFirst()
                add(1, .string)
                return readString(&rest)
            case "-", "0"..."9":
                let number = String(rest.prefix { "0123456789+-.eE".unicodeScalars.contains($0) })
                return isValueNext && Double(number) != nil && take(number.utf8.count, .value, &rest, .value)
            default:
                guard isValueNext,
                    let word = ["true", "false", "null"].first(where: { rest.starts(with: $0.unicodeScalars) })
                else { return false }
                return take(word.count, .value, &rest, .value)
            }
        }

        /// Up to the quote at its end, and whether there is one.
        private mutating func readString(_ rest: inout Substring.UnicodeScalarView) -> Bool {
            var length = 0
            var isEscaped = false
            defer {
                add(length, .string)
                words.append(.string)
            }
            while let next = rest.popFirst() {
                length += UTF16.width(next)
                if next == "\"", !isEscaped { return true }
                isEscaped = next == "\\" && !isEscaped
            }
            return false
        }

        /// All these are of ASCII, so they're as long in UTF-16.
        private mutating func take(
            _ length: Int, _ kind: CodeRun.Kind, _ rest: inout Substring.UnicodeScalarView, _ word: Word? = nil
        ) -> Bool {
            rest.removeFirst(length)
            add(length, kind)
            if let word { words.append(word) }
            return true
        }

        private mutating func add(_ length: Int, _ kind: CodeRun.Kind) {
            guard length > 0 else { return }
            if let last = runs.indices.last, runs[last].kind == kind {
                runs[last].length += length
            } else {
                runs.append(.init(length: length, kind: kind))
            }
        }
    }
}
