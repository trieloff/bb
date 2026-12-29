import SwiftUI

/// A project that no coordinator looks after: where its code is, and how many threads
/// it has. All rows are as tall.
struct ProjectRow: View {
    let project: ProjectSummary

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(project.name).font(.headline).foregroundStyle(Shade.words.inRow).lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let threads { CountLabel(count: threads) }
            }
            Text(project.repository ?? project.folder ?? " ")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(1, reservesSpace: true)
                .truncationMode(.middle)
        }
        .modifier(BesideProjectTile(id: project.id, name: project.name))
        .frame(minHeight: RowSize.least - 8)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("project-row")
    }

    private var threads: CoordinatorFigures.Count? {
        let count = project.threads.count
        guard count > 0 else { return nil }
        return .init(
            label: count == 1 ? "open thread" : "open threads", symbol: "bubble.left.and.bubble.right",
            value: count)
    }
}
