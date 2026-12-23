import SwiftUI

/// A thread's pull request: its number in the colour of its state, and what
/// stands between it and being merged.
struct PullRequestBadge: View {
    let pull: PullRequest
    let showsStatus: Bool

    var body: some View {
        HStack(spacing: 4) {
            HStack(spacing: 2) {
                Image(systemName: symbol)
                    // The triangles are drawn much smaller than the circles.
                    .imageScale(symbol.hasPrefix("arrow") ? .medium : .small)
                Text(verbatim: "#\(pull.number)").monospacedDigit()
            }
            .fontWeight(.medium)
            .readableForeground(color)
            if showsStatus, let status = pull.status {
                Text(status.label).readableForeground(status.tone.color)
            }
        }
        .font(.subheadline)
        .lineLimit(1)
        .accessibilityElement()
        .accessibilityLabel(description)
    }

    private var description: String {
        ["Pull request \(pull.number)", pull.state.rawValue, pull.status?.label]
            .compactMap { $0 }.joined(separator: ", ")
    }

    private var symbol: String {
        switch pull.state {
        case .draft: "circle.dashed"
        case .open: "arrow.triangle.pull"
        case .merged: "arrow.triangle.merge"
        case .closed: "xmark.circle"
        }
    }

    private var color: Color? {
        switch pull.state {
        case .draft: nil
        case .open: .green
        case .merged: .purple
        case .closed: .red
        }
    }
}

extension PullRequest.Status.Tone {
    fileprivate var color: Color? {
        switch self {
        case .waiting: nil
        case .ready: .green
        case .problem: .red
        }
    }
}

extension View {
    /// Text in a colour of the system's, darker on a light background, where
    /// they're too bright to read. Secondary without one.
    func readableForeground(_ color: Color?) -> some View {
        modifier(ReadableForeground(color: color))
    }
}

private struct ReadableForeground: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    let color: Color?

    func body(content: Content) -> some View {
        if let color {
            #if os(visionOS)
                content.foregroundStyle(color)
            #else
                content.foregroundStyle(
                    colorScheme == .light ? color.mix(with: .black, by: 0.35) : color)
            #endif
        } else {
            content.foregroundStyle(.secondary)
        }
    }
}
