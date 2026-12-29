import Observation

/// The same words to several threads.
@MainActor
@Observable
final class GroupReply {
    var text = ""

    var canSend: Bool { text.trimmed != nil }

    /// Goes on with what couldn't be sent, if it's for none but those that still lack it.
    func begin(for threads: [ThreadSummary], on board: ThreadBoard) {
        let unsent = Set(threads.map { board.unsentReplies[$0.id] })
        if unsent.count == 1, let words = unsent.first ?? nil { text = words }
    }

    /// Takes the words at once, so that a second press finds none. Answers which threads
    /// didn't get them.
    @discardableResult
    func send(to threads: [ThreadSummary], on board: ThreadBoard) -> Task<Set<String>, Never>? {
        guard let words = text.trimmed else { return nil }
        text = ""
        return Task {
            // Nil if the person went to another server meanwhile.
            guard let left = await board.attempt(on: threads, { _ in .send(words) }) else { return [] }
            for thread in threads {
                board.unsentReplies[thread.id] = left.contains(thread.id) ? words : nil
            }
            return left
        }
    }
}
