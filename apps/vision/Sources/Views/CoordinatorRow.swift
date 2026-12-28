import SwiftUI

/// A coordinator with what its project is at: what's open there, what it says itself,
/// and at the foot its water of the last week. All rows are as tall, as in Work.
struct CoordinatorRow: View {
    @Environment(AppModel.self) private var model
    let row: ThreadListRow
    let coordinator: Coordinator
    /// Nil for a server that doesn't say what was open. The row asks for it itself.
    let water: () -> WaterPictures.Row?
    var sign: Attention.Entry.Kind?
    /// Whether the list's card ends with it.
    var isLast = false
    let onFold: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize

    /// What's between the words and the card's edges.
    private static let insets = EdgeInsets(top: 9, leading: 20, bottom: 9, trailing: 20)
    /// How round the card's corners are.
    private static let corner = 26.0

    private var name: String { row.family.thread.title.withoutCoordinator }

    private var hasNews: Bool {
        model.board.decisions?.hasNews(row.family.thread, at: model.board.time) ?? false
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                heading
                    .accessibilityElement(children: .ignore)
                    .accessibilityAddTraits(.isStaticText)
                    .accessibilityLabel(row.family.thread.title)
                    .accessibilityValue(spoken)
                if !row.family.members.isEmpty {
                    FoldButton(count: row.family.count, isOpen: row.isOpen, action: onFold) {
                        FoldLabel(count: row.family.count, isOpen: row.isOpen)
                    }
                }
            }
            Text(coordinator.headline.map(model.board.told) ?? row.family.thread.projectName)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(2, reservesSpace: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityHidden(true)
                .learnsNames(in: coordinator.headline)
        }
        .modifier(
            BesideProjectTile(
                id: coordinator.projectID(of: row.family.thread), name: name,
                colours: model.board.colours(of: row.family.thread))
        )
        .overlay(alignment: .topLeading) { NewsDot(isOn: hasNews) }
        .modifier(WaterRow(row: water(), insets: Self.insets, corner: isLast ? Self.corner : 0))
        .listRowInsets(.horizontal, Self.insets.leading)
    }

    /// What it's called and waits for, and to the right as many of its project's
    /// numbers as there's room for.
    @ViewBuilder private var heading: some View {
        if typeSize.isAccessibilitySize {
            // The name needs all of the width.
            VStack(alignment: .leading, spacing: 2) {
                title.frame(maxWidth: .infinity, alignment: .leading)
                ZStack(alignment: .leading) {
                    // As high without any.
                    CountLabel(count: .init(label: "", symbol: GitHubSign.issue.symbol, value: 0)).hidden()
                    numbers { EmptyView() }
                }
            }
        } else {
            numbers {
                Usual(width: 110) { title }.frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func numbers(@ViewBuilder after title: @escaping () -> some View) -> some View {
        let counts = CoordinatorFigures(coordinator: coordinator).others
        return ViewThatFits(in: .horizontal) {
            ForEach((0...counts.count).reversed(), id: \.self) { some in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    title()
                    ForEach(counts.prefix(some)) { CountLabel(count: $0) }
                }
            }
        }
    }

    private var title: some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Text(name).foregroundStyle(Shade.words.inRow).lineLimit(1)
            if let sign {
                Image(systemName: sign.symbol).imageScale(.small).foregroundStyle(sign.shade.inRow)
            }
        }
        .font(.headline)
    }

    private var spoken: String {
        model.board.told(
            coordinator.spoken(
                sign: sign, hasNews: hasNews, isWorking: row.family.isWorking,
                project: row.family.thread.projectName, water: water()?.spoken))
    }
}

/// Asks for as much width as what's in it needs, but no more than is usual. A longer name
/// gives way to what's beside it.
private struct Usual: Layout {
    let width: Double

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let name = subviews.first else { return .zero }
        return name.sizeThatFits(
            ProposedViewSize(
                width: proposal.width ?? min(width, name.sizeThatFits(.unspecified).width),
                height: proposal.height))
    }

    func placeSubviews(
        in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
    ) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}

extension Coordinator {
    /// What its row says, and its card as well, for who can't see them.
    func spoken(
        sign: Attention.Entry.Kind?, hasNews: Bool, isWorking: Bool, project: String, water: String?
    ) -> String {
        ([
            sign?.spoken, hasNews ? "Unread" : nil, isWorking ? "Working" : nil, headline, project,
        ] + CoordinatorFigures(coordinator: self).others.map { "\($0.value) \($0.label)" }
            + [water])
            .compactMap { $0 }.joined(separator: ", ")
    }
}
