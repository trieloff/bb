import Foundation

/// Words of the person's work that the system would take for typos, such as "cdp".
/// The keyboard may not put another in their place.
struct KnownWords: Sendable {
    private let words: Set<String>

    init(_ words: some Sequence<String>) { self.words = Set(words.map { $0.lowercased() }) }

    /// Whether a change is the keyboard's correction of a known word. It corrects the word
    /// before the cursor, while a person selects what they want to write over.
    func refuses(
        _ replacement: String, for range: NSRange, in text: NSString, selected: NSRange
    ) -> Bool {
        guard range.length > 0, range != selected, NSMaxRange(range) <= text.length else { return false }
        let old = Self.word(in: text.substring(with: range))
        let new = Self.word(in: replacement)
        return !new.isEmpty && words.contains(old.lowercased()) && old.lowercased() != new.lowercased()
    }

    /// What to put back where, if all that's between the two texts is a known word that
    /// another took the place of. The range is one of the new text.
    func lost(from old: String, to new: String) -> (word: String, range: NSRange)? {
        let before = Array(old.utf16), after = Array(new.utf16)
        let shorter = min(before.count, after.count)
        var start = 0
        while start < shorter, before[start] == after[start] { start += 1 }
        var end = 0
        while end < shorter - start, before[before.count - 1 - end] == after[after.count - 1 - end] {
            end += 1
        }
        guard start + end < max(before.count, after.count) else { return nil }
        // From the letters that differ to the whole word.
        while start > 0, Self.isLetter(before[start - 1]) { start -= 1 }
        while end > 0, Self.isLetter(before[before.count - end]) { end -= 1 }
        let word = String(decoding: before[start..<(before.count - end)], as: UTF16.self)
        let place = NSRange(location: start, length: after.count - end - start)
        // Without a space that came with it.
        let other = Self.word(in: (new as NSString).substring(with: place))
        guard words.contains(word.lowercased()), !other.isEmpty,
            other.lowercased() != word.lowercased()
        else { return nil }
        return (word, (new as NSString).range(of: other, options: .literal, range: place))
    }

    private static func isLetter(_ unit: UInt16) -> Bool {
        UnicodeScalar(unit).map(CharacterSet.alphanumerics.contains) ?? true
    }

    /// A correction may bring the space or the full stop after the word.
    private static func word(in text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
    }
}
