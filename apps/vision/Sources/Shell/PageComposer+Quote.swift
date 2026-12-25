import SwiftUI

extension PageComposer {
    /// Puts a message in the box as a quote, for the person to write below it.
    func quote(_ text: String) {
        write(Self.quoting(text, after: (written ?? draft).parts))
    }

    /// Puts words in the box that the person can still change, below what's there.
    func suggest(_ text: String) {
        let parts = (written ?? draft).parts
        write(parts + [.text((Self.hasText(parts) ? "\n" : "") + text)])
    }

    private func write(_ parts: [Part]) {
        let end = parts.reduce(0) { length, part in
            switch part {
            case .text(let text): length + text.utf16.count
            case .mention: length + 1
            }
        }
        edit(parts, from: end, to: end)
        // The page answers an edit of another version with the draft as it is,
        // from which the app's box takes it.
        page?("edit", [["version": -1, "parts": [], "from": 0, "to": 0]])
        requestFocus(true)
    }

    /// The way the page does it for "Add to chat".
    static func quoting(_ text: String, after parts: [Part]) -> [Part] {
        let quote = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.isEmpty ? ">" : "> \($0)" }.joined(separator: "\n")
        return parts + [.text((hasText(parts) ? "\n" : "") + quote + "\n")]
    }

    /// What's written, in words.
    var words: String {
        (written ?? draft).parts.map { part in
            switch part {
            case .text(let text): text
            case .mention(_, let label): label
            }
        }.joined().trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
