import Foundation

/// What Siri says, for someone who can't look.
enum SiriWords {
    /// More would be forgotten by the time it ends.
    private static let most = 3

    static func waiting(_ entries: [Attention.Entry]) -> String {
        guard !entries.isEmpty else { return "Nothing needs you." }
        let count = entries.count == 1 ? "1 thing waits." : "\(entries.count) things wait."
        let first = entries.prefix(most).map { "\($0.headline): \($0.short ?? $0.text)" }
        let rest = entries.count - first.count
        return ([count] + first.map(ended) + (rest > 0 ? ["And \(rest) more."] : [])).joined(separator: " ")
    }

    /// The first that one word answers, with its answers.
    static func next(in entries: [Attention.Entry]) -> (Attention.Entry, [AttentionChoice])? {
        for entry in entries {
            let choices = entry.choices.filter { if case .answer = $0.effect { true } else { false } }
            // A single one is only a way out, such as skipping a key.
            if choices.count > 1 { return (entry, choices) }
        }
        return nil
    }

    private static func ended(_ words: String) -> String {
        words.last.map { ".?!".contains($0) } == true ? words : words + "."
    }
}
