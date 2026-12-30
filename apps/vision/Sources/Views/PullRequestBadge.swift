import SwiftUI

/// A thread's pull request: its number with the sign and colour GitHub gives its state, how its
/// checks went, and in words what else stands between it and being merged.
struct PullRequestBadge: View {
    let pull: PullRequest
    let showsStatus: Bool

    /// One in the queue has a sign that says so.
    private var remark: PullRequest.Status? { pull.attention == "queued" ? nil : pull.remark }

    var body: some View {
        HStack(spacing: 6) {
            HStack(spacing: 2) {
                Image(sign: pull.sign.symbol)
                Text(verbatim: "#\(pull.number)").monospacedDigit()
            }
            .foregroundStyle(pull.sign.shade.inRow)
            if let checks = pull.checksSign {
                ChecksBadge(
                    sign: checks, words: showsStatus ? pull.checksWords : nil, progress: pull.checksProgress)
            }
            if showsStatus, let remark {
                Text(remark.label)
                    .foregroundStyle((remark.tone == .ready ? Shade.pullOpen : .softWords).inRow)
            }
        }
        .font(.subheadline)
        .lineLimit(1)
        .fixedSize()
        .accessibilityElement()
        .accessibilityLabel(pull.spoken)
    }
}

/// How checks went: a sign, or a ring while they run, and how many of them if there's room.
struct ChecksBadge: View {
    let sign: ChecksSign
    var words: String?
    var progress: ProgressSign?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            if sign == .running {
                ProgressRing(sign: progress ?? .running).imageScale(.small)
            } else {
                Image(systemName: sign.symbol).imageScale(.small).bold()
            }
            // The tick says it all.
            if let words, sign != .passed { Text(words).monospacedDigit() }
        }
        .foregroundStyle(sign.shade.inRow)
        .lineLimit(1)
        .accessibilityElement()
        .accessibilityLabel([words ?? sign.spoken, progress?.spoken].compactMap(\.self).joined(separator: ", "))
    }
}

extension PullRequest {
    var isDone: Bool { state == .merged || state == .closed }

    var spoken: String {
        // The sign may have said it already.
        let remark = attention == "queued" ? nil : remark?.label
        return ["Pull request \(number)", sign.spoken, remark, checksWords, checksProgress?.spoken].compactMap(\.self)
            .joined(separator: ", ")
    }
}
