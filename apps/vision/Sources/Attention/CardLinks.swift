import Foundation

/// The links in what a card says. The plugin takes them out of the agent's Markdown, so the
/// text itself is only words, and whoever knows nothing of links shows those.
struct CardLinks: Equatable, Sendable {
    struct Link: Equatable, Sendable, Decodable {
        /// Counted in UTF-16.
        let at, length: Int
        let url: String
    }

    struct Place: Equatable {
        let range: Range<String.Index>
        let url: URL
    }

    var links: [Link] = []

    /// Where they are in the text. One that doesn't fit it is left out, as are those that lead
    /// anywhere but to a web page: other addresses do things in the app.
    func places(in text: String) -> [Place] {
        let count = text.utf16.count
        var end = 0
        return links.compactMap { link in
            // Subtracted, as a sum could be too large for a number.
            guard link.at >= end, link.length > 0, link.at <= count, link.length <= count - link.at,
                let url = Self.page(link.url),
                // Not in the middle of an emoji.
                let start = Self.edge(link.at, in: text), let stop = Self.edge(link.at + link.length, in: text)
            else { return nil }
            end = link.at + link.length
            return Place(range: start..<stop, url: url)
        }
    }

    /// The text without what's empty around it, and the links where they are then.
    func trimming(_ text: String) -> (text: String, links: Self)? {
        guard let words = text.trimmed, let start = text.range(of: words)?.lowerBound else { return nil }
        let cut = start.utf16Offset(in: text)
        guard cut > 0 else { return (words, self) }
        let moved = links.filter { $0.at >= cut }.map { Link(at: $0.at - cut, length: $0.length, url: $0.url) }
        return (words, Self(links: moved))
    }

    /// The text with the links in it that `write` makes of their words. An address that's written
    /// out stays as it is: it's one already.
    func written(in text: String, _ write: (_ words: String, _ address: String) -> String) -> String {
        var written = ""
        var end = text.startIndex
        for place in places(in: text) {
            let (words, address) = (String(text[place.range]), place.url.absoluteString)
            guard words != address else { continue }
            written += text[end..<place.range.lowerBound] + write(words, address)
            end = place.range.upperBound
        }
        return written + text[end...]
    }

    /// As a message has a link.
    static func markdown(_ words: String, _ address: String) -> String {
        let escaped = words.replacing(/[\\\[\]]/) { "\\\($0.output)" }
        // One of its own would end it.
        let hasBrackets = address.contains { "()".contains($0) }
        return "[\(escaped)](\(hasBrackets ? "<\(address)>" : address))"
    }

    private static func page(_ address: String) -> URL? {
        guard let url = URL(string: address), ["http", "https"].contains(url.scheme?.lowercased()),
            url.host()?.isEmpty == false
        else { return nil }
        return url
    }

    /// Nil within a character.
    private static func edge(_ place: Int, in text: String) -> String.Index? {
        String.Index(String.Index(utf16Offset: place, in: text), within: text)
    }
}

extension CardLinks: Decodable {
    /// Never fails: a card without its links is better than none.
    init(from decoder: any Decoder) {
        links = (try? KnownElements<Link>(from: decoder).elements) ?? []
    }
}
