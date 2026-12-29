import Observation

/// The same words to several threads.
@MainActor
@Observable
final class GroupReply {
    var text = ""

    var canSend: Bool { text.trimmed != nil }

    /// Takes the words at once, so that a second press finds none. If they don't get to all, the
    /// board has them for the next reply.
    @discardableResult
    func send(to threads: [ThreadSummary], on board: ThreadBoard) -> Task<Void, Never>? {
        guard let words = text.trimmed else { return nil }
        text = ""
        return Task {
            let isSent = await board.perform(on: threads) { _ in .send(words) }
            // Without a failure the person went to another server meanwhile.
            if !isSent, board.actionFailure != nil { board.unsentReply = words }
        }
    }

    /// Goes on with what couldn't be sent.
    func begin(on board: ThreadBoard) {
        text = board.unsentReply ?? ""
        board.unsentReply = nil
    }
}
