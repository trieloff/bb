import Foundation

/// Something quoted at the start of a message, which the box shows apart from
/// the text. In the page's draft it's lines with a `>` before them.
struct Quote: Equatable, Identifiable, Sendable {
    /// Its place among the quotes.
    let id: Int
    /// What the draft has for it, up to where the next thing begins.
    let parts: [MessageDraft.Part]
    let text: String
}

extension Quote {
    /// Stands for a mention, which counts as one character.
    private static let mention: Character = "\u{FFFC}"

    /// Takes the quotes off the start of a draft. One further down stays where it
    /// is: the words around it are about it. So does one that's still being written,
    /// which ends where the draft does.
    static func split(_ parts: [MessageDraft.Part], isWriting: Bool = false)
        -> (quotes: [Quote], rest: [MessageDraft.Part])
    {
        let text = flat(parts, naming: false) as NSString
        var quotes: [Quote] = []
        var start = 0
        while let end = endOfQuote(in: text, from: start) {
            if isWriting, end == text.length, text.character(at: end - 1) != 10 { break }
            let raw = parts.slice(start..<end)
            let lines = flat(raw, naming: true).split(separator: "\n").map {
                $0.dropFirst($0.hasPrefix("> ") ? 2 : 1)
            }
            let words = lines.joined(separator: "\n")
            // Only the sign for one so far.
            guard words.contains(where: { !$0.isWhitespace }) else { break }
            quotes.append(Quote(id: quotes.count, parts: raw, text: words))
            start = end
        }
        let rest = parts.slice(start..<text.length)
        return (quotes, rest)
    }

    /// The quotes as they go before `rest`, with an empty line in between.
    static func prefix(_ quotes: [Quote], before rest: [MessageDraft.Part])
        -> [MessageDraft.Part]
    {
        let parts = quotes.reduce([]) { $0.joined(with: $1.parts) }
        guard !parts.isEmpty, !rest.isEmpty else { return parts }
        let breaks = flat(parts, naming: false).reversed().prefix { $0 == "\n" }.count
        return parts.joined(with: [.text(String(repeating: "\n", count: max(0, 2 - breaks)))])
    }

    private static func flat(_ parts: [MessageDraft.Part], naming: Bool) -> String {
        parts.map { part in
            switch part {
            case .text(let text): text
            case .mention(_, _, let label): naming ? label : String(mention)
            }
        }.joined()
    }

    /// Where the lines quoted from here and the empty ones after them end.
    private static func endOfQuote(in text: NSString, from start: Int) -> Int? {
        var end = start
        while end < text.length {
            let line = text.lineRange(for: NSRange(location: end, length: 0))
            let words = text.substring(with: line)
            guard words.hasPrefix("> ") || words == ">" || words == ">\n" else { break }
            end = line.upperBound
        }
        guard end > start else { return nil }
        var next = end
        while next < text.length, text.character(at: next) == 10 { next += 1 }
        // A line right below a quote still belongs to it.
        return next == end && next < text.length ? nil : next
    }
}
