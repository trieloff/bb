import SwiftUI

/// A coordinator with what its project is at: what it says itself, what's open
/// there, and how long things have taken lately.
struct CoordinatorRow: View {
    @Environment(AppModel.self) private var model
    let row: ThreadListRow
    let coordinator: Coordinator
    let pace: Pace
    var sign: Attention.Entry.Kind?
    let onFold: () -> Void

    @ScaledMetric(relativeTo: .body) private var width = 68.0
    @ScaledMetric(relativeTo: .body) private var height = 26.0
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.colorScheme) private var scheme
    @Environment(\.backgroundProminence) private var prominence

    private var name: String { row.family.thread.title.withoutCoordinator }

    private var hasNews: Bool {
        model.board.decisions?.hasNews(row.family.thread, at: model.board.time) ?? false
    }

    /// One with nothing to do has a line only.
    private var isBrief: Bool {
        sign == nil && coordinator.isQuiet && !pace.hasLine && row.family.members.isEmpty
    }

    var body: some View {
        // Beside very large words there's no room for the line.
        let layout =
            typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 14))
        layout {
            VStack(alignment: .leading, spacing: 3) {
                title
                Text(coordinator.headline ?? row.family.thread.projectName)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(isBrief ? 1 : 2)
                if !counts.isEmpty { figures }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isStaticText)
            .accessibilityLabel(row.family.thread.title)
            .accessibilityValue(spoken)
            side
        }
        .padding(.vertical, 2)
        .frame(minHeight: RowSize.least)
    }

    private var title: some View {
        let words = Text(name)
        return
            (sign.map {
                Text(
                    "\(words)\u{00A0}\(Text(Image(systemName: $0.symbol)).foregroundStyle($0.shade.inRow))")
            } ?? words)
            .fontWeight(hasNews ? .semibold : .regular)
            .lineLimit(2)
    }

    private var counts: [CoordinatorFigures.Count] {
        // The sign says that something is asked.
        CoordinatorFigures(coordinator: coordinator).counts.filter { $0.label != "open questions" }
    }

    private var figures: some View {
        WrappingRow(spacing: 12, lineSpacing: 2) {
            ForEach(counts) { CountLabel(count: $0) }
        }
    }

    @ViewBuilder
    private var side: some View {
        let hasFold = !row.family.members.isEmpty
        if pace.hasLine || hasFold {
            VStack(alignment: .trailing, spacing: 6) {
                if pace.hasLine {
                    PaceLine(pace: pace, shade: shade, width: 1.7, mark: 0, saysTime: false)
                        .environment(\.colorScheme, prominence == .increased ? .dark : scheme)
                        .frame(width: width, height: height)
                        .accessibilityHidden(true)
                }
                if hasFold {
                    FoldButton(count: row.family.count, isOpen: row.isOpen, action: onFold) {
                        FoldLabel(count: row.family.count, isOpen: row.isOpen)
                    }
                }
            }
        }
    }

    /// A day or longer is slow, whatever the project.
    private var shade: Shade {
        (pace.hours.last { $0 != nil }?.map(\.self) ?? 0) >= 24 ? .alarming : .quietLine
    }

    private var spoken: String {
        ([
            sign?.spoken, hasNews ? "Unread" : nil,
            row.family.isWorking ? "Working" : nil, coordinator.headline,
            row.family.thread.projectName,
        ] + counts.map { "\($0.value) \($0.label)" } + [pace.hasLine ? pace.caption : nil])
            .compactMap { $0 }.joined(separator: ", ")
    }
}
