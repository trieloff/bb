import SwiftUI

extension ThreadSummary.State {
    var symbol: String {
        switch self {
        case .needsYou: Attention.Entry.Kind.question.symbol
        case .failed: Attention.Entry.Kind.failed.symbol
        case .running: "circle.dotted"
        case .unread: "inset.filled.circle"
        case .idle: "circle"
        }
    }

    /// Only for what's waiting for the person. The sign alone says the rest: green and blue may be
    /// the thread's own.
    var shade: Shade {
        switch self {
        case .needsYou: Attention.Entry.Kind.question.shade
        case .failed: .alarming
        case .running, .unread, .idle: .softWords
        }
    }
}
