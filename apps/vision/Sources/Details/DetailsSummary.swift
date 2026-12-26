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
        Grid(alignment: .leading, horizontalSpacing: 0, verticalSpacing: 6) {
            ForEach(Array(stride(from: 0, to: figures.count, by: columns)), id: \.self) { start in
                GridRow {
                    ForEach(figures[start..<min(start + columns, figures.count)]) { cell($0) }
                }
            }
        }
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
            .font(.title2.weight(.semibold))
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
        .frame(minWidth: 44, minHeight: RowSize.least, alignment: .leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(.rect)
    }
}
