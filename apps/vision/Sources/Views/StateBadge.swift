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
}
