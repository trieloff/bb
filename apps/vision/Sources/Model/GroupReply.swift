import Observation

/// The same words to several threads.
@MainActor
@Observable
final class GroupReply {
    /// What didn't get to all, and to which it didn't.
    struct Unsent: Equatable {
        let words: String
        var threads: Set<String>
    }

    var text = ""

    var canSend: Bool { text.trimmed != nil }

    /// Goes on with what couldn't be sent, if it's for none but those that still lack it.
    func begin(for threads: [ThreadSummary], on board: ThreadBoard) {
        guard let unsent = board.unsentReply, unsent.threads.isSuperset(of: threads.map(\.id)) else { return }
        text = unsent.words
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
            if !left.isEmpty {
                board.unsentReply = Unsent(words: words, threads: left)
            } else if var unsent = board.unsentReply {
                unsent.threads.subtract(threads.map(\.id))
                board.unsentReply = unsent.threads.isEmpty ? nil : unsent
            }
            return left
        }
    }
}
