import SwiftUI

/// What the details have, in the order they have it.
enum DetailsPart: Hashable, Sendable { case decisions, pulls, threads, changes, memory }

/// All of a thread's details at a glance: a line of signs with numbers. Each leads to
/// its part.
struct DetailsSummary: View {
    struct Figure: Identifiable, Equatable {
        struct Piece: Equatable {
            let text: String
            var shade: Shade?
        }

        let part: DetailsPart
        var symbol: String?
        var shade = Shade.softWords
        let pieces: [Piece]
        let spoken: String

        /// Not the part, for which the details would lead to the figure itself.
        var id: String { "\(part)" }
    }

    let figures: [Figure]
    let onChoose: (DetailsPart) -> Void

    var body: some View {
        // One alone only repeats what's right below it.
        if figures.count > 1 {
            ViewThatFits(in: .horizontal) {
                line
                ScrollView(.horizontal) { line }.scrollIndicators(.hidden)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("details-summary")
        }
    }

    private var line: some View {
        HStack(spacing: 0) {
            ForEach(figures) { figure in
                Button { onChoose(figure.part) } label: { label(figure) }
                    .buttonStyle(RoomyButtonStyle(width: 44, height: 44))
                    .lightsUp(in: .capsule)
                    .accessibilityLabel(figure.spoken)
            }
        }
        // In line with the titles below.
        .padding(.horizontal, 4)
    }

    private func label(_ figure: Figure) -> some View {
        HStack(spacing: 5) {
            if let symbol = figure.symbol {
                Image(systemName: symbol).foregroundStyle(figure.shade)
            }
            ForEach(Array(figure.pieces.enumerated()), id: \.offset) { _, piece in
                Text(piece.text).foregroundStyle(piece.shade ?? Shade.words).monospacedDigit()
            }
        }
        .font(.subheadline.weight(.semibold))
        .lineLimit(1)
        .fixedSize()
        .padding(.horizontal, 10)
    }
}

extension DetailsSummary.Figure {
    static func decisions(_ entries: [Attention.Entry]) -> Self? {
        guard let first = entries.first else { return nil }
        return .init(
            part: .decisions, symbol: first.kind.symbol, shade: first.kind.shade, count: entries.count,
            "open decision")
    }

    /// Those that are open, or if there are none, what became of the others.
    static func pulls(_ pulls: [PullRequest]) -> Self? {
        let open = pulls.filter { $0.state != .merged && $0.state != .closed }
        let shown = open.isEmpty ? pulls : open
        guard let first = shown.first else { return nil }
        let isBroken = open.contains { $0.state == .open && $0.status?.tone == .problem }
        let state = open.isEmpty ? "" : "open "
        return .init(
            part: .pulls, symbol: first.symbol, shade: isBroken ? .alarming : first.shade, count: shown.count,
            state + "pull request")
    }

    /// Those at work, or if there are none, all.
    static func threads(_ states: [ThreadSummary.State]) -> Self? {
        guard !states.isEmpty else { return nil }
        let working = states.count { $0 == .running }
        return working > 0
            ? .init(part: .threads, symbol: "circle.dotted", shade: .going, count: working, "working thread")
            : .init(
                part: .threads, symbol: ActivePart.threads.symbol, shade: .softWords, count: states.count,
                "thread")
    }

    static func changes(_ changes: ThreadFacts.Changes) -> Self? {
        guard changes.files > 0 else { return nil }
        return .init(
            part: .changes,
            pieces: [
                .init(text: "+\(changes.insertions.formatted())", shade: .pullOpen),
                .init(text: "−\(changes.deletions.formatted())", shade: .alarming),
            ], spoken: "\(changes.insertions) lines added, \(changes.deletions) removed")
    }

    static func memory(_ usage: ContextUsage) -> Self {
        let share = usage.share.formatted(.percent.precision(.fractionLength(0)))
        return .init(
            part: .memory, symbol: "gauge.with.dots.needle.50percent", pieces: [.init(text: share)],
            spoken: "Memory \(share) full")
    }

    private init(part: DetailsPart, symbol: String, shade: Shade, count: Int, _ name: String) {
        self.init(
            part: part, symbol: symbol, shade: shade, pieces: [.init(text: count.formatted())],
            spoken: "\(count) \(name)\(count == 1 ? "" : "s")")
    }
}
