import SwiftUI

extension ThreadSummary.State {
    var symbol: String {
        switch self {
        case .needsYou: "questionmark.circle.fill"
        case .failed: "exclamationmark.triangle.fill"
        case .running: "circle.dotted"
        case .unread: "inset.filled.circle"
        case .idle: "circle"
        }
    }

    /// Only for what's waiting for the person. The sign alone says the rest: green and blue may be
    /// the thread's own.
    var color: Color {
        switch self {
        case .needsYou: .orange
        case .failed: .red
        case .running, .unread, .idle: .gray
        }
    }
}
