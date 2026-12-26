import SwiftUI

/// All of a thread's details at a glance: its numbers, large, in columns. Each leads to
/// its part, where it has one.
struct DetailsSummary: View {
    let figures: [ThreadFigure]
    let onChoose: (DetailsPart) -> Void

    /// More beside each other can't be told apart.
    private static let most = 4

    var body: some View {
        if !figures.isEmpty {
            ViewThatFits(in: .horizontal) {
                if figures.count <= Self.most { grid(figures.count) }
                grid(max(2, min(Self.most, (figures.count + 1) / 2)))
                grid(2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("details-summary")
        }
    }

    private func grid(_ columns: Int) -> some View {
        EvenColumns(columns: columns) { ForEach(figures) { cell($0) } }
        // In line with the titles below.
        .padding(.horizontal, 4)
    }

    @ViewBuilder
    private func cell(_ figure: ThreadFigure) -> some View {
        if let part = figure.part {
            Button { onChoose(part) } label: { label(figure) }
                .buttonStyle(.plain)
                .lightsUp(in: .rect(cornerRadius: 12))
                .accessibilityLabel(figure.spoken)
        } else {
            label(figure)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(figure.spoken)
        }
    }

    private func label(_ figure: ThreadFigure) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                ForEach(Array(figure.pieces.enumerated()), id: \.offset) { _, piece in
                    Text(piece.text).foregroundStyle(piece.shade ?? Shade.words)
                }
            }
            .font(.title2.bold())
            .monospacedDigit()
            HStack(spacing: 4) {
                if let symbol = figure.symbol {
                    Image(systemName: symbol).imageScale(.small).foregroundStyle(figure.shade)
                }
                Text(figure.caption).foregroundStyle(Shade.softWords)
            }
            .font(.footnote)
        }
        .lineLimit(1)
        .fixedSize()
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .frame(minWidth: Reach.hand, minHeight: RowSize.least, alignment: .leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(.rect)
    }
}

/// Columns as wide as each other, none narrower than the widest of what's in them.
private struct EvenColumns: Layout {
    let columns: Int
    private let gap = 6.0

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        let least = (sizes.map(\.width).max() ?? 0) * Double(columns)
        let offered = proposal.width ?? 0
        let height = heights(sizes).reduce(-gap) { $0 + $1 + gap }
        return CGSize(width: offered.isFinite ? max(least, offered) : least, height: max(0, height))
    }

    func placeSubviews(
        in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
    ) {
        let rows = heights(subviews.map { $0.sizeThatFits(.unspecified) })
        let width = bounds.width / Double(columns)
        var y = bounds.minY
        for (row, height) in rows.enumerated() {
            for (column, view) in subviews.dropFirst(row * columns).prefix(columns).enumerated() {
                view.place(
                    at: CGPoint(x: bounds.minX + width * Double(column), y: y),
                    proposal: ProposedViewSize(width: width, height: height))
            }
            y += height + gap
        }
    }

    private func heights(_ sizes: [CGSize]) -> [Double] {
        stride(from: 0, to: sizes.count, by: columns).map { start in
            sizes[start..<min(start + columns, sizes.count)].map(\.height).max() ?? 0
        }
    }
}
