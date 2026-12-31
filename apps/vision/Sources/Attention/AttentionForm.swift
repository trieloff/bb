import Foundation

/// Answers with more to them than a tap: several questions, and own words.
extension Attention.Entry {
    /// The questions to go through one by one; nil where a tap answers it all.
    var form: [Question]? {
        guard kind == .question, isAnswerable else { return nil }
        if let questions, questions.count > 1 { return questions }
        guard multiSelect else { return nil }
        return [
            Question(
                id: questions?.first?.id ?? "only", prompt: text, multiSelect: true,
                allowFreeText: allowsText, options: options)
        ]
    }

    /// What becomes of the person's own words; nil where they aren't an answer.
    var replyAction: AttentionAnswer.Action? {
        // An older server lists its one question as well.
        kind == .question ? (isAnswerable && allowsText && form == nil ? .answer : nil) : writtenAction
    }

    var replyPrompt: String {
        switch kind {
        case .plan: "What should change?"
        case .stuck, .failed, .ready: "Write to \(name)…"
        default: options.isEmpty ? "Your answer…" : "Reply…"
        }
    }

    /// What to ask one that's stuck, for the person to change.
    var suggestedWords: String? {
        guard kind == .stuck, case .answer(let answer) = mainChoice?.effect else { return nil }
        return answer.text
    }

    func reply(_ words: String) -> AttentionAnswer? {
        guard let replyAction, let words = words.trimmed else { return nil }
        return replyAction == .answer ? pick([], text: words) : act(replyAction, text: words)
    }

    /// Answers to `form`.
    func answer(_ replies: [String: AttentionAnswer.Reply]) -> AttentionAnswer {
        if let questions, questions.count > 1 {
            return AttentionAnswer(entryID: id, action: .answer, replies: replies)
        }
        let reply = replies.values.first ?? .init()
        return pick(reply.selected, text: reply.freeText)
    }

    var hasPictures: Bool { options.contains(where: \.isPictured) }
    var hasRecordings: Bool { options.contains(where: \.isRecording) }

    /// The options one looks at, by their places. Those that aren't pictured are among them, unless
    /// there are recordings: then each kind has a part of its own.
    var pictured: [Int] { options.indices.filter { !hasRecordings || options[$0].isPictured } }
}

extension Attention.Entry.Option {
    private static var mark: Regex<Substring> { /\s*\((?i:recommended|empfohlen)\)\s*$/ }

    /// Agents mark a suggestion in its label.
    var isSuggested: Bool { label.contains(Self.mark) }
    var title: String { label.replacing(Self.mark, with: "") }
}

extension String {
    /// Without the space around it; nil if that's all there is.
    var trimmed: String? {
        let words = trimmingCharacters(in: .whitespacesAndNewlines)
        return words.isEmpty ? nil : words
    }
}
