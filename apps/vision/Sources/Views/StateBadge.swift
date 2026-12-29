import SwiftUI

extension ThreadSummary.State {
    /// Nothing says of a thread that it rests, except where its sign has a place of its own.
    static let resting = "bubble.left.and.bubble.right"

    var symbol: String {
        switch self {
        case .needsYou: Attention.Entry.Kind.question.symbol
        case .failed: Attention.Entry.Kind.failed.symbol
        case .running: "gearshape"
        case .unread: NewsSign.symbol
        case .idle: Self.resting
        }
    }

    /// Only for what's waiting for the person, and for news. The sign alone says the rest: green may
    /// be the thread's own.
    var shade: Shade {
        switch self {
        case .needsYou: Attention.Entry.Kind.question.shade
        case .failed: .alarming
        case .unread: NewsSign.shade
        case .running, .idle: .softWords
        }
    }
}
