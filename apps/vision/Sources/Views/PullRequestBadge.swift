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
                Image(sign: pull.sign.symbol)
                Text(verbatim: "#\(pull.number)").monospacedDigit()
            }
            .foregroundStyle(pull.sign.shade.inRow)
            if let status, showsStatus || status.tone == .problem {
                HStack(spacing: 2) {
                    if status.tone == .problem {
                        Image(systemName: "xmark").imageScale(.small).bold()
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
        // The sign may have said it already.
        let status = isDone || isQueued && attention == "queued" ? nil : status?.label
        return ["Pull request \(number)", sign.spoken, status].compactMap { $0 }.joined(separator: ", ")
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
