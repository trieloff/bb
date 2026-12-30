import SwiftUI

/// What a coordinator's project has open, as numbers with GitHub's signs.
struct CoordinatorFigures {
    let coordinator: Coordinator

    struct Count: Identifiable, Equatable {
        let label: String
        let symbol: String
        var shade = Shade.softWords
        let value: Int
        var id: String { label }

        /// "1 open issue", as the labels are for several.
        var spoken: String {
            let label = value == 1 ? label.replacing(/(request|issue|question|worker)s/) { $0.1 } : label
            return "\(value) \(label)"
        }
    }

    /// Only what there is any of, in the order of the plugin's own sidebar.
    var counts: [Count] {
        func count(_ label: String, _ sign: GitHubSign, _ value: Int) -> Count {
            Count(label: label, symbol: sign.symbol, shade: sign.shade, value: value)
        }
        let question = Attention.Entry.Kind.question
        var counts = [
            Count(
                label: "open questions", symbol: question.symbol, shade: question.shade,
                value: coordinator.openQuestions)
        ]
        if let metrics = coordinator.metrics {
            counts += [
                count("open pull requests", .pull, metrics.open),
                count("draft pull requests", .pullDraft, metrics.draft),
                Count(
                    label: "failing pull requests", symbol: ChecksSign.failed.symbol,
                    shade: ChecksSign.failed.shade, value: metrics.failing),
                // Hundreds of them are nothing new, so they're without the colour.
                Count(label: "open issues", symbol: GitHubSign.issue.symbol, value: metrics.issues),
            ]
        }
        if let pulls = coordinator.archivedPulls {
            counts += [
                count("linked pull requests open", .pull, pulls.open),
                count("linked pull requests in draft", .pullDraft, pulls.draft),
                count("linked pull requests merged", .pullMerged, pulls.merged),
                count("linked pull requests closed", .pullClosed, pulls.closed),
            ]
        }
        if let workers = coordinator.archivedWorkers {
            // Only the plugin knows of coordinators, so it's there.
            let ending = Ending.settled
            counts.append(
                Count(label: "workers \(ending.word.lowercased())", symbol: ending.symbol, value: workers))
        }
        return counts.filter { $0.value > 0 }
    }
}

extension CoordinatorFigures {
    /// Without the open questions, where a sign says that something is asked.
    var others: [Count] { counts.filter { $0.label != "open questions" } }

    /// What fails, what's open and the issues, where there's room for little: drafts count as open,
    /// and those that fail don't.
    var brief: [Count] {
        guard let metrics = coordinator.metrics else { return [] }
        return [
            Count(
                label: "failing pull requests", symbol: ChecksSign.failed.symbol,
                shade: ChecksSign.failed.shade, value: metrics.failing),
            Count(
                label: "open pull requests", symbol: GitHubSign.pull.symbol, shade: GitHubSign.pull.shade,
                value: metrics.open + metrics.draft - metrics.failing),
            Count(label: "open issues", symbol: GitHubSign.issue.symbol, value: metrics.issues),
        ].filter { $0.value > 0 }
    }
}

struct CountLabel: View {
    let count: CoordinatorFigures.Count

    var body: some View {
        HStack(spacing: 3) {
            Image(sign: count.symbol).signedInRow(count.shade)
            Text(count.value, format: .number).monospacedDigit()
        }
        .font(.footnote)
        .foregroundStyle(count.shade.inWriting.inRow)
        .lineLimit(1)
        .fixedSize()
        .accessibilityElement()
        .accessibilityLabel(count.spoken)
    }
}
