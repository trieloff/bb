import SwiftUI

/// A project: where its code is, and how many threads it has. All rows are as tall.
struct ProjectRow: View {
    let project: ProjectSummary
    /// With what was searched for in it.
    var title: MarkedText?
    var colours: SkyColours?
    var pulls = 0
    var isArchived = false

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(title?.attributed ?? AttributedString(project.name)).font(.headline).foregroundStyle(Shade.words.inRow).lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let threads { CountLabel(count: threads) }
                if pulls > 0 {
                    CountLabel(
                        count: .init(
                            label: "open pull requests", symbol: GitHubSign.pull.symbol,
                            shade: GitHubSign.pull.shade, value: pulls))
                }
            }
            Text(place)
                .font(.subheadline)
                .foregroundStyle(Shade.softWords.inRow)
                .lineLimit(1, reservesSpace: true)
                .truncationMode(.middle)
        }
        .modifier(BesideProjectDisc(id: project.id, name: project.name, colours: colours))
        .frame(minHeight: RowSize.least - 8)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("project-row")
    }

    private var place: String {
        let place = project.repository ?? project.folder
        return isArchived ? ["Archived", place].compactMap(\.self).joined(separator: ", ") : place ?? " "
    }

    private var threads: CoordinatorFigures.Count? {
        let count = project.threads.count
        guard count > 0 else { return nil }
        return .init(
            label: count == 1 ? "open thread" : "open threads", symbol: "bubble.left.and.bubble.right",
            value: count)
    }
}
