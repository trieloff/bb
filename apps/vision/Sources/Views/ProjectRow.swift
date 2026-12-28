import SwiftUI

/// A project that no coordinator's row stands for: where its code is, or who looks
/// after it, and how many threads it has. All rows are as tall.
struct ProjectRow: View {
    let item: ProjectListItem

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(item.project.name).font(.headline).foregroundStyle(Shade.words.inRow).lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let threads { CountLabel(count: threads) }
            }
            detail
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(1, reservesSpace: true)
                .truncationMode(.middle)
        }
        .modifier(BesideProjectTile(id: item.id, name: item.project.name))
        .frame(minHeight: RowSize.least - 8)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("project-row")
    }

    @ViewBuilder
    private var detail: some View {
        if let coordinator = item.coordinator {
            Label {
                Text(coordinator.title.withoutCoordinator)
            } icon: {
                Image(systemName: Coordinator.symbol).imageScale(.small)
                    .accessibilityLabel("Coordinator")
            }
            .labelStyle(CloseLabel())
        } else {
            Text(item.project.repository ?? item.project.folder ?? " ")
        }
    }

    private var threads: CoordinatorFigures.Count? {
        let count = item.project.threads.count
        guard count > 0 else { return nil }
        return .init(
            label: count == 1 ? "open thread" : "open threads", symbol: "bubble.left.and.bubble.right",
            value: count)
    }
}

/// With the sign as near as in a sentence.
private struct CloseLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            configuration.icon
            configuration.title
        }
    }
}
