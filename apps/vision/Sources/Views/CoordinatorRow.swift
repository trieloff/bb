import SwiftUI

/// A coordinator with what its project is at: what's open there, what it says itself,
/// and how long things have taken lately. All rows are as tall, as in Work.
struct CoordinatorRow: View {
    @Environment(AppModel.self) private var model
    let row: ThreadListRow
    let coordinator: Coordinator
    let pace: Pace
    var sign: Attention.Entry.Kind?
    let onFold: () -> Void

    @ScaledMetric(relativeTo: .body) private var width = 68.0
    /// With the count below it no more than two lines.
    @ScaledMetric(relativeTo: .subheadline) private var height = Self.lineHeight
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.colorScheme) private var scheme
    @Environment(\.backgroundProminence) private var prominence

    #if targetEnvironment(macCatalyst)
        private static let lineHeight = 13.0
    #else
        private static let lineHeight = 19.0
    #endif

    private var name: String { row.family.thread.title.withoutCoordinator }

    private var hasNews: Bool {
        model.board.decisions?.hasNews(row.family.thread, at: model.board.time) ?? false
    }

    var body: some View {
        // Beside very large words there's no room for the line.
        let layout =
            typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 14))
        VStack(alignment: .leading, spacing: 2) {
            heading
                .accessibilityElement(children: .ignore)
                .accessibilityAddTraits(.isStaticText)
                .accessibilityLabel(row.family.thread.title)
                .accessibilityValue(spoken)
            layout {
                Text(coordinator.headline ?? row.family.thread.projectName)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(2, reservesSpace: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityHidden(true)
                side
            }
        }
        .modifier(
            BesideProjectTile(
                id: coordinator.projectID(of: row.family.thread), name: name,
                colours: model.board.colours(of: row.family.thread))
        )
        .overlay(alignment: .topLeading) { NewsDot(isOn: hasNews) }
    }

    /// What it's called and waits for, and to the right as many of its project's
    /// numbers as there's room for.
    private var heading: some View {
        let counts = CoordinatorFigures(coordinator: coordinator).others
        return ViewThatFits(in: .horizontal) {
            ForEach((0...counts.count).reversed(), id: \.self) { some in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    title.frame(minWidth: 0, idealWidth: 110, maxWidth: .infinity, alignment: .leading)
                    ForEach(counts.prefix(some)) { CountLabel(count: $0) }
                }
            }
        }
    }

    private var title: some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Text(name).lineLimit(1)
            if let sign {
                Image(systemName: sign.symbol).imageScale(.small).foregroundStyle(sign.shade.inRow)
            }
        }
        .font(.headline)
    }

    @ViewBuilder
    private var side: some View {
        let hasFold = !row.family.members.isEmpty
        if pace.hasLine || hasFold {
            VStack(alignment: .trailing, spacing: 0) {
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
        coordinator.spoken(
            sign: sign, hasNews: hasNews, isWorking: row.family.isWorking,
            project: row.family.thread.projectName, pace: pace)
    }
}

extension Coordinator {
    /// What its row says, and its card as well, for who can't see them.
    func spoken(
        sign: Attention.Entry.Kind?, hasNews: Bool, isWorking: Bool, project: String, pace: Pace
    ) -> String {
        ([
            sign?.spoken, hasNews ? "Unread" : nil, isWorking ? "Working" : nil, headline, project,
        ] + CoordinatorFigures(coordinator: self).others.map { "\($0.value) \($0.label)" }
            + [pace.hasLine ? pace.caption : nil])
            .compactMap { $0 }.joined(separator: ", ")
    }
}
