import SwiftUI

/// A thread's pull request: its number with the sign and colour GitHub gives its
/// state, and what stands between it and being merged. What failed has a sign of
/// its own, so that nothing depends on colour.
struct PullRequestBadge: View {
    let pull: PullRequest
    let showsStatus: Bool

    private var status: PullRequest.Status? { pull.isDone ? nil : pull.status }

    var body: some View {
        HStack(spacing: 5) {
            HStack(spacing: 2) {
                Image(systemName: pull.symbol)
                    // The triangles are drawn much smaller than the circles.
                    .imageScale(pull.symbol.hasPrefix("arrow") ? .medium : .small)
                Text(verbatim: "#\(pull.number)").monospacedDigit()
            }
            .fontWeight(.medium)
            .foregroundStyle(pull.shade.inRow)
            if let status, showsStatus || status.tone == .problem {
                HStack(spacing: 2) {
                    if status.tone == .problem {
                        Image(systemName: "xmark").imageScale(.small).fontWeight(.bold)
                    }
                    if showsStatus { Text(status.label) }
                }
                .foregroundStyle(status.tone.shade.inRow)
            }
        }
        .font(.subheadline)
        .lineLimit(1)
        .fixedSize()
        .accessibilityElement()
        .accessibilityLabel(pull.spoken)
    }
}

extension PullRequest {
    var isDone: Bool { state == .merged || state == .closed }

    var spoken: String {
        ["Pull request \(number)", state.rawValue, isDone ? nil : status?.label]
            .compactMap { $0 }.joined(separator: ", ")
    }

    var symbol: String {
        switch state {
        case .draft: "circle.dashed"
        case .open: "arrow.triangle.pull"
        case .merged: "arrow.triangle.merge"
        case .closed: "xmark.circle"
        }
    }

    var shade: Shade {
        switch state {
        case .draft: .pullDraft
        case .open: .pullOpen
        case .merged: .pullMerged
        case .closed: .alarming
        }
    }
}

extension PullRequest.Status.Tone {
    fileprivate var shade: Shade {
        switch self {
        case .waiting: .softWords
        case .ready: .pullOpen
        case .problem: .alarming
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
