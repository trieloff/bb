import Foundation

/// What the person writes to have something suggested, such as `@` and a name,
/// and which letters of a suggestion are those.
enum SuggestionMatch {
    struct Found: Equatable, Sendable {
        let trigger: Character
        let query: String
        /// Where the trigger is in the text, and where the cursor is after it.
        let start, end: Int

        var isCommand: Bool { trigger == "/" || trigger == "$" }
    }

    /// The last trigger before the cursor that what's behind it belongs to: a name
    /// may have several words, but a command has one. `commands` are what a command
    /// may begin with, and `mentions` what the server's plugins add to `@` and `#`.
    static func find(
        in parts: [MessageDraft.Part], at cursor: Int, commands: Set<Character> = ["/"],
        mentions: Set<Character> = []
    ) -> Found? {
        let mentions = mentions.union(["@", "#"])
        let text = parts.map { part in
            switch part {
            case .text(let text): text
            // Nothing goes on across one.
            case .mention: "\n"
            }
        }.joined() as NSString
        let end = min(cursor, text.length)
        var start = end
        while start > 0 {
            start -= 1
            guard let letter = text.substring(with: NSRange(location: start, length: 1)).first else {
                continue
            }
            if letter.isNewline { return nil }
            let isCommand = commands.contains(letter)
            guard isCommand || mentions.contains(letter), isStart(start, in: text) else { continue }
            let query = text.substring(with: NSRange(location: start + 1, length: end - start - 1))
            if isCommand, query.contains(where: \.isWhitespace) { continue }
            if query.first?.isWhitespace == true { return nil }
            return Found(trigger: letter, query: query, start: start, end: end)
        }
        return nil
    }

    private static func isStart(_ index: Int, in text: NSString) -> Bool {
        guard index > 0 else { return true }
        let before = text.substring(with: NSRange(location: index - 1, length: 1))
        return before.allSatisfy { $0.isWhitespace || "([{".contains($0) }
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
