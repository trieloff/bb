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

    var color: Color {
        switch self {
        case .needsYou: .orange
        case .failed: .red
        case .running: .blue
        case .unread: .green
        case .idle: .gray
        }
    }
}

struct StateBadge: View {
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    let state: ThreadSummary.State

    var body: some View {
        Image(systemName: state.symbol)
            .symbolEffect(.rotate, options: .repeat(.continuous), isActive: state == .running && !reducesMotion)
            .foregroundStyle(state == .idle ? AnyShapeStyle(.tertiary) : AnyShapeStyle(state.color))
            .accessibilityLabel(state.label)
    }
}
