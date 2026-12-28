import SwiftUI

/// What a coordinator's project has open, as numbers with GitHub's signs.
struct CoordinatorFigures {
    let coordinator: Coordinator

    struct Count: Identifiable, Equatable {
        let label: String
        let symbol: String
        let value: Int
        var id: String { label }

        var shade: Shade {
            switch label {
            case "open questions": .asking
            case "open pull requests", "linked pull requests open": .pullOpen
            case "draft pull requests", "linked pull requests in draft": .pullDraft
            case "failing pull requests", "linked pull requests closed": .alarming
            case "linked pull requests merged": .pullMerged
            default: .softWords
            }
        }
    }

    /// Only what there is any of, in the order of the plugin's own sidebar.
    var counts: [Count] {
        func count(_ label: String, _ symbol: String, _ value: Int) -> Count {
            Count(label: label, symbol: symbol, value: value)
        }
        var counts = [
            count("open questions", "questionmark.circle.fill", coordinator.openQuestions)
        ]
        if let metrics = coordinator.metrics {
            counts += [
                count("open pull requests", "arrow.triangle.pull", metrics.open),
                count("draft pull requests", "circle.dashed", metrics.draft),
                count("failing pull requests", "xmark", metrics.failing),
                count("open issues", "smallcircle.filled.circle", metrics.issues),
            ]
        }
        if let pulls = coordinator.archivedPulls {
            counts += [
                count("linked pull requests open", "arrow.triangle.pull", pulls.open),
                count("linked pull requests in draft", "circle.dashed", pulls.draft),
                count("linked pull requests merged", "arrow.triangle.merge", pulls.merged),
                count("linked pull requests closed", "xmark.circle", pulls.closed),
            ]
        }
        if let workers = coordinator.archivedWorkers {
            counts.append(count("workers archived", "archivebox", workers))
        }
        return counts.filter { $0.value > 0 }
    }
}

extension CoordinatorFigures {
    /// Without the open questions, where a sign says that something is asked.
    var others: [Count] { counts.filter { $0.label != "open questions" } }
}

struct CountLabel: View {
    let count: CoordinatorFigures.Count

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: count.symbol)
                // The triangles are drawn much smaller than the circles.
                .imageScale(count.symbol.hasPrefix("arrow") ? .medium : .small)
            Text(count.value, format: .number).monospacedDigit()
        }
        .font(.footnote)
        .foregroundStyle(count.shade.inRow)
        .lineLimit(1)
        .fixedSize()
        .accessibilityElement()
        .accessibilityLabel("\(count.value) \(count.label)")
    }
}
