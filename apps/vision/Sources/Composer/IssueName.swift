import Foundation

/// How a message names an issue: `#12`, or `owner/name#12` for one of another repository.
enum IssueName {
    /// Not within a word or an address.
    nonisolated(unsafe) private static let pattern =
        /(?:^|[^\w\/#.\-])((?:[\w.\-]+\/[\w.\-]+)?#[1-9]\d*)(?!\w)/

    static func ranges(in text: String) -> [Range<String.Index>] {
        guard text.contains("#") else { return [] }
        return text.matches(of: pattern).map { $0.output.1.startIndex..<$0.output.1.endIndex }
    }

    static func all(in parts: [MessageDraft.Part]) -> Set<String> {
        Set(
            parts.flatMap { part -> [String] in
                guard case .text(let text) = part else { return [] }
                return ranges(in: text).map { String(text[$0]) }
            })
    }

    /// With a space on either side that has a word.
    static func adding(
        _ name: String, to parts: [MessageDraft.Part], at cursor: Int
    ) -> ([MessageDraft.Part], cursor: Int) {
        let place = min(max(cursor, 0), parts.length)
        let before = parts.slice(0..<place)
        let after = parts.slice(place..<max(place, parts.length))
        let words = (isApart(before.last, atEnd: true) ? "" : " ") + name
            + (after.isEmpty || !isApart(after.first, atEnd: false) ? " " : "")
        return (
            before.joined(with: [.text(words)]).joined(with: after), place + words.utf16.count
        )
    }

    private static func isApart(_ part: MessageDraft.Part?, atEnd: Bool) -> Bool {
        switch part {
        case nil: true
        case .mention: false
        case .text(let text): (atEnd ? text.last : text.first)?.isWhitespace ?? true
        }
    }

    /// Along with the space after it.
    static func removing(
        _ name: String, from parts: [MessageDraft.Part]
    ) -> ([MessageDraft.Part], cursor: Int) {
        var at = 0
        var cursor = parts.length
        var left: [MessageDraft.Part] = []
        for part in parts {
            guard case .text(var text) = part else {
                left = left.joined(with: [part])
                at += part.length
                continue
            }
            for range in ranges(in: text).reversed() where text[range] == name {
                var end = range.upperBound
                if end < text.endIndex, text[end] == " " { end = text.index(after: end) }
                cursor = at + text[..<range.lowerBound].utf16.count
                text.removeSubrange(range.lowerBound..<end)
            }
            at += text.utf16.count
            if !text.isEmpty { left = left.joined(with: [.text(text)]) }
        }
        return (left, min(cursor, left.length))
    }
}
