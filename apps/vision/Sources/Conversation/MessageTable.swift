import Foundation

extension MessageText {
    struct Table: Equatable, Sendable {
        enum Alignment: Equatable, Sendable { case leading, center, trailing }

        /// What the Markdown says; nil where it leaves that open.
        let alignments: [Alignment?]
        /// All have as many cells.
        let rows: [[AttributedString]]
        /// Whether the first row names the columns.
        let hasHeader: Bool
        /// Which columns are of numbers.
        let numeric: [Bool]
        /// The threads and projects it names.
        let mentions: Set<URL>

        init(alignments: [Alignment?], rows: [[AttributedString]], hasHeader: Bool) {
            // Some leave the names out, and the line below them is still there.
            let isNamed = hasHeader && rows.first?.contains { !$0.characters.isEmpty } == true
            let rows = hasHeader && !isNamed ? Array(rows.dropFirst()) : rows
            let count = rows.map(\.count).max() ?? alignments.count
            (self.rows, self.hasHeader) = (rows, isNamed)
            self.alignments = (0..<count).map { alignments.indices.contains($0) ? alignments[$0] : nil }
            let body = rows.dropFirst(isNamed ? 1 : 0)
            numeric = (0..<count).map { column in
                TableNumbers.areNumbers(
                    body.map { String($0[column].characters) },
                    named: isNamed ? String(rows[0][column].characters) : "")
            }
            mentions = Set(
                rows.joined().flatMap { cell in
                    cell.runs.compactMap { $0.link }.filter { $0.scheme == MessageLink.scheme }
                })
        }

        var columns: Int { alignments.count }
        var body: ArraySlice<[AttributedString]> { rows.dropFirst(hasHeader ? 1 : 0) }

        /// Numbers stand below each other, unless the Markdown wants it otherwise.
        func side(_ column: Int) -> Alignment {
            alignments[column] ?? (numeric[column] ? .trailing : .leading)
        }

        func dropLast() -> Self {
            .init(alignments: alignments, rows: rows.dropLast(), hasHeader: hasHeader)
        }

        static func == (left: Self, right: Self) -> Bool {
            left.rows == right.rows && left.alignments == right.alignments && left.hasHeader == right.hasHeader
        }
    }
}

/// How the tables of a text are to be aligned. Foundation doesn't tell a column that's to
/// stand on the left from one of which nothing is said, so the lines below the names are
/// read once more.
final class TableMarks {
    private var lines: [[MessageText.Table.Alignment?]] = []

    init(_ source: String) {
        guard source.contains(":-") || source.contains("-:") else { return }
        nonisolated(unsafe) let marks = /[ \t>]*\|?[ \t]*:?-+:?[ \t]*(\|[ \t]*:?-+:?[ \t]*)*\|?[ \t]*/
        for line in source.split(whereSeparator: \.isNewline)
        where line.contains("-") && line.contains("|") && line.wholeMatch(of: marks) != nil {
            lines.append(
                line.split { "| \t>".contains($0) }.map { mark in
                    switch (mark.hasPrefix(":"), mark.hasSuffix(":")) {
                    case (true, true): .center
                    case (true, false): .leading
                    case (false, true): .trailing
                    default: nil
                    }
                })
        }
    }

    /// Those of the next table, in the order they're read.
    func next(_ columns: [PresentationIntent.TableColumn]) -> [MessageText.Table.Alignment?] {
        let known = columns.map { column -> MessageText.Table.Alignment? in
            switch column.alignment {
            case .center: .center
            case .right: .trailing
            default: nil
            }
        }
        // A line that only looks like one, as in code, isn't this table's.
        while let line = lines.first {
            lines.removeFirst()
            if line.map({ $0 == .leading ? nil : $0 }) == known { return line }
        }
        return known
    }
}

/// Tells numbers from what only has digits in it.
enum TableNumbers {
    /// Most cells have one, and the others little.
    static func areNumbers(_ cells: [String], named name: String) -> Bool {
        let cells = cells.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !isNothing($0) }
        let numbers = cells.filter(isNumber)
        guard !numbers.isEmpty, numbers.count * 3 >= cells.count * 2,
            numbers.count == cells.count || cells.allSatisfy({ $0.count <= 12 || isNumber($0) })
        else { return false }
        // Without a unit it may be what something is called: an issue, a version, a year.
        let areBare = numbers.allSatisfy { $0.allSatisfy { $0.isNumber || $0 == "." } }
        return !areBare || !isName(name, numbers)
    }

    private static func isNothing(_ cell: String) -> Bool {
        ["", "-", "–", "—", "?", "…", "n/a", "none"].contains(cell.lowercased())
    }

    private static let names: Set<String> = [
        "#", "pr", "pull request", "issue", "id", "pid", "no", "nr", "number", "run", "job", "version", "release",
        "build", "port", "year", "line", "commit", "code", "step", "shard",
    ]

    private static func isName(_ name: String, _ numbers: [String]) -> Bool {
        if numbers.allSatisfy({ $0.count == 4 && ($0.hasPrefix("19") || $0.hasPrefix("20")) }) { return true }
        let name = name.lowercased().trimmingCharacters(in: .whitespaces.union(.init(charactersIn: ".:")))
        return names.contains(name) || name.hasSuffix(" version") || name.hasSuffix(" id") || name.hasSuffix(" number")
    }

    static func isNumber(_ cell: String) -> Bool {
        guard cell.count <= 24, cell.contains(where: \.isASCIIDigit) else { return false }
        nonisolated(unsafe) let pattern = number
        guard let match = cell.wholeMatch(of: pattern) else { return false }
        return !months.contains(String(match.unit ?? "").lowercased().prefix(3).description)
    }

    private static let months: Set<String> = [
        "jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec",
    ]

    /// "about 170%", "1.2 GB", "−86", "$4", "12 min", "38–39 s", "76 (57%)", "1 h 20 min".
    private nonisolated(unsafe) static let number =
        /(?:(?:about|around|roughly|almost|nearly|over|under|up to|at least|at most|only|ca\.?)\s+)?[~≈<>≤≥±+\-−–]{0,2}\s?[$€£¥]?(?:\d{1,3}(?:[,'’ \x{202F}]\d{3})+(?:\.\d+)?|\d+(?:[.,]\d+)?)(?:\s?[–\-\/→]\s?[$€£¥]?\d[\d,]*(?:\.\d+)?)?(?:\s?(?<unit>[%‰×°€]|°[CF]|\p{L}{1,8}(?:\/\p{L}{1,5})?))?(?:\s\d+\s?\p{L}{1,3})?(?:\s\([^()]{1,12}\))?/
        .ignoresCase()
}

extension Character {
    fileprivate var isASCIIDigit: Bool { ("0"..."9").contains(self) }
}
