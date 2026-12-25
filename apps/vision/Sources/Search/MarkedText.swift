import SwiftUI

/// A text and the parts of it that a search found.
struct MarkedText: Equatable, Sendable {
    let text: String
    let marks: [Range<String.Index>]

    /// `ranges` count as JavaScript does, in UTF-16.
    init(_ text: String, ranges: [Range<Int>]) {
        self.text = text
        marks = ranges.compactMap { range in
            guard range.lowerBound >= 0, range.upperBound <= text.utf16.count,
                let start = String.Index(
                    String.Index(utf16Offset: range.lowerBound, in: text), within: text),
                let end = String.Index(
                    String.Index(utf16Offset: range.upperBound, in: text), within: text),
                start < end
            else { return nil }
            return start..<end
        }
    }

    init(_ text: String, positions: [Int]) {
        var ranges: [Range<Int>] = []
        for position in positions.sorted() {
            if let last = ranges.last, last.upperBound >= position {
                ranges[ranges.count - 1] = last.lowerBound..<max(last.upperBound, position + 1)
            } else {
                ranges.append(position..<(position + 1))
            }
        }
        self.init(text, ranges: ranges)
    }

    /// Marks each of the words wherever it is.
    init(_ text: String, words: [String]) {
        self.text = text
        var marks: [Range<String.Index>] = []
        for word in words where !word.isEmpty {
            var rest = text.startIndex..<text.endIndex
            while let found = text.range(
                of: word, options: [.caseInsensitive, .diacriticInsensitive], range: rest)
            {
                marks.append(found)
                rest = found.upperBound..<text.endIndex
            }
        }
        self.marks = marks.sorted { $0.lowerBound < $1.lowerBound }
    }

    private init(text: String, marks: [Range<String.Index>]) {
        self.text = text
        self.marks = marks
    }

    /// Words of a query, as they're looked for.
    static func words(in query: String) -> [String] {
        query.split(whereSeparator: \.isWhitespace).map(String.init)
    }

    /// Begins shortly before the first mark, so a few lines show it.
    func beginning(before room: Int) -> MarkedText {
        guard let first = marks.first,
            text.distance(from: text.startIndex, to: first.lowerBound) > room
        else { return self }
        let from = text.index(first.lowerBound, offsetBy: -room)
        let start = text[from..<first.lowerBound].firstIndex(where: \.isWhitespace)
            .map { text.index(after: $0) } ?? from
        let lead = text.utf16.distance(from: text.startIndex, to: start)
        return MarkedText(
            "…" + text[start...],
            ranges: marks.map {
                (text.utf16.distance(from: text.startIndex, to: $0.lowerBound) - lead + 1)..<(text
                    .utf16.distance(from: text.startIndex, to: $0.upperBound) - lead + 1)
            })
    }

    /// Bold as well as set off, and VoiceOver says it a little higher.
    var attributed: AttributedString {
        var result = AttributedString(text)
        for mark in marks {
            guard let range = Range(mark, in: result) else { continue }
            #if os(visionOS)
                // The accent is too faint on glass.
                result[range].foregroundColor = .primary
                result[range].backgroundColor = .white.opacity(0.2)
            #else
                result[range].foregroundColor = .accentColor
            #endif
            result[range].inlinePresentationIntent = .stronglyEmphasized
            result[range].accessibilitySpeechAdjustedPitch = 0.3
        }
        return result
    }
}
