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
}
