import Foundation

/// Something quoted at the start of a message, which the box shows apart from
/// the text. In the page's draft it's lines with a `>` before them.
struct Quote: Equatable, Identifiable, Sendable {
    /// Its place among the quotes.
    let id: Int
    /// What the draft has for it, up to where the next thing begins.
    let parts: [PageComposer.Part]
    let text: String
}

extension Quote {
    /// Stands for a mention, which counts as one character.
    private static let mention: Character = "\u{FFFC}"

    /// Takes the quotes off the start of a draft. One further down stays where it
    /// is: the words around it are about it.
    static func split(_ parts: [PageComposer.Part])
        -> (quotes: [Quote], rest: [PageComposer.Part], length: Int)
    {
        let text = flat(parts, naming: false) as NSString
        var quotes: [Quote] = []
        var start = 0
        while let end = endOfQuote(in: text, from: start) {
            let range = NSRange(location: start, length: end - start)
            let raw = slice(parts, range)
            let lines = flat(raw, naming: true).split(separator: "\n").map {
                $0.dropFirst($0.hasPrefix("> ") ? 2 : 1)
            }
            quotes.append(
                Quote(id: quotes.count, parts: raw, text: lines.joined(separator: "\n")))
            start = end
        }
        let rest = slice(parts, NSRange(location: start, length: text.length - start))
        return (quotes, rest, start)
    }

    /// The quotes as they go before `rest`, with an empty line in between.
    static func prefix(_ quotes: [Quote], before rest: [PageComposer.Part])
        -> [PageComposer.Part]
    {
        let parts = quotes.map(\.parts).reduce([], joined)
        guard !parts.isEmpty, !rest.isEmpty, !flat(parts, naming: false).hasSuffix("\n\n") else {
            return parts
        }
        return joined(parts, [.text("\n\n")])
    }

    static func joined(_ first: [PageComposer.Part], _ second: [PageComposer.Part])
        -> [PageComposer.Part]
    {
        guard case .text(let end)? = first.last, case .text(let start)? = second.first else {
            return first + second
        }
        return first.dropLast() + [.text(end + start)] + second.dropFirst()
    }

    static func length(_ parts: [PageComposer.Part]) -> Int {
        (flat(parts, naming: false) as NSString).length
    }

    private static func flat(_ parts: [PageComposer.Part], naming: Bool) -> String {
        parts.map { part in
            switch part {
            case .text(let text): text
            case .mention(_, let label): naming ? label : String(mention)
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

    private static func slice(_ parts: [PageComposer.Part], _ range: NSRange)
        -> [PageComposer.Part]
    {
        var at = 0
        return parts.compactMap { part in
            let length = length([part])
            defer { at += length }
            let shared = NSIntersectionRange(NSRange(location: at, length: length), range)
            guard shared.length > 0 else { return nil }
            guard case .text(let text) = part else { return part }
            return .text(
                (text as NSString).substring(
                    with: NSRange(location: shared.location - at, length: shared.length)))
        }
    }
}
