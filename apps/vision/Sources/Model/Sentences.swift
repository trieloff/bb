import Foundation
import NaturalLanguage

/// What a card says, in sentences: the first is its headline, and what's asked among the rest is
/// marked.
struct Sentences: Equatable, Sendable {
    /// Each without what's empty around it, in their order.
    let all: [Range<String.Index>]
    /// Those that end in a question mark.
    let questions: [Range<String.Index>]

    private final class Kept {
        let sentences: Sentences
        init(_ sentences: Sentences) { self.sentences = sentences }
    }

    /// A card is drawn often, and says the same.
    nonisolated(unsafe) private static let known: NSCache<NSString, Kept> = {
        let cache = NSCache<NSString, Kept>()
        cache.countLimit = 100
        return cache
    }()

    /// - Parameter text: kept as UTF-8, as places in an equal text that isn't count differently.
    static func of(_ text: String) -> Self {
        if let kept = known.object(forKey: text as NSString) { return kept.sentences }
        let sentences = Self(text)
        known.setObject(Kept(sentences), forKey: text as NSString)
        return sentences
    }

    init(_ text: String) {
        let tokenizer = NLTokenizer(unit: .sentence)
        tokenizer.string = text
        var all: [Range<String.Index>] = []
        tokenizer.enumerateTokens(in: text.startIndex..<text.endIndex) { range, _ in
            guard let sentence = Self.trimmed(range, in: text) else { return true }
            if let last = all.last, Self.goesOn(text[last], text[last.upperBound..<sentence.lowerBound], text[sentence]) {
                all[all.count - 1] = last.lowerBound..<sentence.upperBound
            } else {
                all.append(sentence)
            }
            return true
        }
        self.all = all
        questions = all.filter { Self.asks(text[$0]) }
    }

    /// Whether the dot before it ended no sentence.
    private static func goesOn(_ before: Substring, _ between: Substring, _ next: Substring) -> Bool {
        if between.contains(where: \.isNewline) { return false }
        if let end = before.last, "?？！。｡".contains(end) { return false }
        if between.isEmpty || next.first?.isLowercase == true { return true }
        let word = before.split(whereSeparator: \.isWhitespace).last ?? ""
        return Self.shortened.contains(word.trimmingPrefix(while: { !$0.isLetter }).lowercased())
    }

    /// What's written with a dot and mostly goes on after it.
    private static let shortened: Set = [
        "e.g.", "i.e.", "vs.", "cf.", "approx.", "ca.", "no.", "nr.", "fig.", "mr.", "ms.", "mrs.", "dr.", "st.",
        "z.b.", "bzw.", "d.h.", "u.a.", "z.", "d.", "u.",
    ]

    private static func asks(_ sentence: Substring) -> Bool {
        let end = sentence.trimmingSuffix { "\"'”’»)]*_".contains($0) }
        guard end.reversed().prefix(while: { "?!？؟…".contains($0) }).contains(where: { "?？؟".contains($0) })
        else { return false }
        // An address may end in one.
        return end.split(whereSeparator: \.isWhitespace).last.map { !$0.contains("://") } ?? false
    }

    private static func trimmed(_ range: Range<String.Index>, in text: String) -> Range<String.Index>? {
        guard let first = text[range].firstIndex(where: { !$0.isWhitespace }),
            let last = text[range].lastIndex(where: { !$0.isWhitespace })
        else { return nil }
        return first..<text.index(after: last)
    }
}

extension Substring {
    fileprivate func trimmingSuffix(while isMeant: (Character) -> Bool) -> Substring {
        var words = self
        while let last = words.last, isMeant(last) { words.removeLast() }
        return words
    }
}

/// A card's words as they're set: its headline, and the rest below it.
struct AskedWords: Equatable {
    struct Part: Equatable {
        let text: String
        var links = CardLinks()
        /// What stands on a band.
        var questions: [Range<String.Index>] = []
    }

    let lead: Part
    var rest: Part?

    init(_ text: String, _ links: CardLinks) {
        var text = text
        text.makeContiguousUTF8()
        let sentences = Sentences.of(text)
        let places = links.places(in: text)
        // Words of a link aren't torn apart.
        let isTorn = { (end: String.Index) in places.contains { $0.range.lowerBound < end && end < $0.range.upperBound } }
        guard let first = sentences.all.first,
            let cut = sentences.all.dropLast().map(\.upperBound).first(where: { !isTorn($0) }),
            let next = sentences.all.first(where: { $0.lowerBound >= cut })?.lowerBound
        else {
            lead = Part(text: text, links: links)
            return
        }
        func part(_ range: Range<String.Index>) -> Part {
            let words = String(text[range])
            let start = range.lowerBound.utf16Offset(in: text)
            func moved(_ index: String.Index) -> String.Index {
                String.Index(utf16Offset: index.utf16Offset(in: text) - start, in: words)
            }
            return Part(
                text: words, links: links.within(range, of: text),
                questions: sentences.questions.filter { $0.lowerBound >= range.lowerBound && $0.upperBound <= range.upperBound }
                    .map { moved($0.lowerBound)..<moved($0.upperBound) })
        }
        lead = part(first.lowerBound..<cut)
        rest = part(next..<(sentences.all.last?.upperBound ?? text.endIndex))
    }
}

extension CardLinks {
    /// Those in a part of the text, where they are in that.
    fileprivate func within(_ part: Range<String.Index>, of text: String) -> Self {
        let (start, end) = (part.lowerBound.utf16Offset(in: text), part.upperBound.utf16Offset(in: text))
        return Self(
            links: links.filter { $0.at >= start && $0.length <= end - $0.at }
                .map { Link(at: $0.at - start, length: $0.length, url: $0.url) })
    }
}
