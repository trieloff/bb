import Foundation

/// Which letters of a suggestion are those the person wrote after `@` or `/`.
enum SuggestionMatch {
    /// What's being looked for: the words from the last `@` before the cursor, or
    /// the one word from a `/`.
    static func query(in parts: [PageComposer.Part], at cursor: Int) -> String {
        let text = parts.map { part in
            switch part {
            case .text(let text): text
            // The space keeps it apart from what's written behind it.
            case .mention: " "
            }
        }.joined()
        let before = (text as NSString).substring(to: min(cursor, (text as NSString).length))
        let line = before.split(separator: "\n", omittingEmptySubsequences: false).last ?? ""
        for index in line.indices.reversed() {
            let letter = line[index]
            let isFirst = index == line.startIndex || line[line.index(before: index)].isWhitespace
            guard isFirst, letter == "@" || letter == "/" else { continue }
            let query = line[line.index(after: index)...]
            if letter == "/", query.contains(where: \.isWhitespace) { continue }
            return query.trimmingCharacters(in: .whitespaces)
        }
        return ""
    }

    /// Where `query` is in `title`: in one piece, at the start of a word if that's
    /// possible, or else letter by letter.
    static func ranges(of query: String, in title: String) -> [Range<String.Index>] {
        guard !query.isEmpty else { return [] }
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        var pieces: [Range<String.Index>] = []
        var start = title.startIndex
        while let found = title.range(of: query, options: options, range: start..<title.endIndex),
            !found.isEmpty
        {
            pieces.append(found)
            start = found.upperBound
        }
        let isWordStart = { (index: String.Index) in
            index == title.startIndex || !title[title.index(before: index)].isLetter
        }
        if let best = pieces.first(where: { isWordStart($0.lowerBound) }) ?? pieces.first {
            return [best]
        }
        var letters: [Range<String.Index>] = []
        var from = title.startIndex
        for letter in query where !letter.isWhitespace {
            guard
                let found = title.range(
                    of: String(letter), options: options, range: from..<title.endIndex)
            else { return [] }
            letters.append(found)
            from = found.upperBound
        }
        return letters
    }
}
