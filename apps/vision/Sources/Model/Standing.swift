import Foundation

/// How a thread stands wherever it's named: first what waits for the person, as in the Inbox,
/// and then its own state. Whatever shows one has the sign, its colour and the words from here.
extension ThreadSummary {
    struct Standing: Equatable, Sendable {
        /// The first thing that waits in it.
        var kind: Attention.Entry.Kind?
        let state: State
        /// If it's done with.
        var ending: Ending?

        var isWorking: Bool { state == .running }

        /// Whether its agent wants an answer.
        var asks: Bool { kind?.asks ?? (state == .needsYou) }

        /// Whether nothing else is to be said than that there's something new in it.
        var isNews: Bool { kind == nil && ending == nil && state == .unread }

        /// Nil if there's nothing to say, as for news, which has a dot instead. Without a shade of
        /// its own it's in the thread's.
        var sign: ThreadTile.Sign? {
            if let kind { return .init(symbol: kind.symbol, shade: kind.shade) }
            if let ending { return .init(symbol: ending.symbol) }
            return switch state {
            case .needsYou: .init(symbol: state.symbol, shade: Attention.Entry.Kind.question.shade)
            case .failed: .init(symbol: state.symbol, shade: Attention.Entry.Kind.failed.shade)
            case .running: .init(symbol: state.symbol)
            case .unread, .idle: nil
            }
        }

        /// The sign, where only what waits for the person has one.
        var waitingSign: ThreadTile.Sign? { waits ? sign : nil }
        private var waits: Bool { kind != nil || ending == nil && (state == .needsYou || state == .failed) }

        /// Where a sign alone is too little, as the person has something to do. An agent can work on
        /// while its card waits.
        var word: String? {
            guard waits, !isWorking else { return nil }
            if asks { return State.needsYou.label }
            return switch kind {
            case .stuck, .failed: kind?.spoken
            case nil: state.label
            default: nil
            }
        }

        /// All of it for who can't see the sign: "Question, Working".
        var spoken: String {
            if let kind { return isWorking ? "\(kind.spoken), \(state.label)" : kind.spoken }
            return ending?.word ?? state.label
        }

        /// The same where only what waits is said.
        var spokenWaiting: String? { waits ? spoken : nil }
    }
}

extension Attention {
    /// The first thing that waits in each thread, and in each coordinator with its workers.
    /// - Parameter entries: in the order of the Inbox.
    static func firstKinds(of entries: [Entry]) -> [String: Entry.Kind] {
        entries.reduce(into: [:]) { kinds, entry in
            for id in [entry.threadID, entry.coordinator?.threadID].compactMap(\.self) where kinds[id] == nil {
                kinds[id] = entry.kind
            }
        }
    }
}

extension ThreadSummary.Standing {
    /// - Parameters:
    ///   - kinds: what waits in each thread.
    ///   - decisions: nil without the plugin, and then there's no more to know than its own state.
    init(of thread: ThreadSummary, _ kinds: [String: Attention.Entry.Kind], _ decisions: Decisions?, at time: Date) {
        kind = decisions == nil ? nil : kinds[thread.id]
        // One that failed and was snoozed comes back later.
        let rests = thread.state == .failed && decisions?.isSnoozed(thread, at: time) == true
        state = rests ? .idle : thread.state
        let isOver = thread.archivedAt != nil && thread.state != .running
        ending = isOver ? decisions == nil ? .archived : .settled : nil
    }
}

extension ThreadBoard {
    func standing(of thread: ThreadSummary) -> ThreadSummary.Standing {
        .init(of: thread, desk.kinds, decisions, at: time)
    }

    func atWork(for threadID: String) -> [ThreadSummary] { threads.atWork(for: threadID, standing: standing) }
}

extension [ThreadSummary] {
    /// Those that a thread started and that are at work or wait for an answer, the waiting ones
    /// first.
    func atWork(for threadID: String, standing: (ThreadSummary) -> ThreadSummary.Standing) -> [ThreadSummary] {
        filter { $0.familyID == threadID }.map { (thread: $0, standing: standing($0)) }
            .filter { $0.standing.asks || $0.standing.isWorking }
            .sorted {
                ($0.standing.asks ? 0 : 1, $1.thread.attentionAt) < ($1.standing.asks ? 0 : 1, $0.thread.attentionAt)
            }
            .map(\.thread)
    }
}
