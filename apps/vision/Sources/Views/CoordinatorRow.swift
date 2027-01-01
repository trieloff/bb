import SwiftUI

/// The coordinators that need the person, or are at work, each in a row.
struct CoordinatorRows: View {
    @Environment(AppModel.self) private var model
    @Environment(\.threadHand) private var hand
    @Environment(\.threadOrder) private var order
    let families: [ThreadFamily]
    let coordinators: [String: Coordinator]
    /// What waits for the person, by coordinator; nil for those where it's about their work.
    var entries: [String: [Attention.Entry]]?

    var body: some View {
        ForEach(families) { family in
            CoordinatorRow(
                family: family, coordinator: coordinators[family.id], entries: entries.map { $0[family.id] ?? [] }
            )
            .tag(family.id)
            .modifier(RowPlace(id: family.id))
            .modifier(PinDraggable(id: family.id))
            .modifier(ThreadSwipeActions(family: family, hand: hand) { order.next(after: family.id) })
        }
    }
}

/// A coordinator with what the person has to do for it, or with what it says itself and how
/// many work for it. All rows of a group are as tall.
struct CoordinatorRow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    let family: ThreadFamily
    /// Nil if it has just stopped being one.
    let coordinator: Coordinator?
    /// The first one first; nil in the group of those at work.
    var entries: [Attention.Entry]?

    private var thread: ThreadSummary { family.thread }
    private var name: String { thread.title.withoutCoordinator }
    private var words: String {
        model.board.told(entries?.first?.text ?? coordinator?.headline ?? thread.projectName)
    }

    private var hasNews: Bool {
        model.board.decisions?.hasNews(thread, at: model.board.time) ?? false
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                CoordinatorName(name: name)
                    .font(.headline)
                    .frame(maxWidth: .infinity, alignment: .leading)
                // It's higher than the name beside it, and with a number a little more.
                sign.frame(height: 0)
            }
            Text(words)
                .font(.subheadline)
                // What's asked is what one comes for.
                .foregroundStyle((entries == nil ? Shade.softWords : .words).inRow)
                .lineLimit(entries == nil ? 1 : 2, reservesSpace: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .learnsNames(in: entries?.first?.text ?? coordinator?.headline)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isStaticText)
        .accessibilityLabel(thread.title)
        .accessibilityValue(spoken)
        .modifier(
            BesideProjectDisc(
                id: coordinator?.projectID(of: thread) ?? thread.projectID, name: name,
                colours: model.board.colours(of: thread))
        )
        .marksNews(hasNews, y: 10.5)
        .listRowInsets(.horizontal, 20)
    }

    /// What it wants and how often, or how many work for it.
    @ViewBuilder private var sign: some View {
        if let entries, let kind = entries.first?.kind {
            label(kind.symbol, entries.count > 1 ? entries.count : nil, kind.shade)
        } else if entries == nil {
            let workers = coordinator?.openThreads ?? 0
            label("gearshape.fill", workers > 0 ? workers : nil, .going)
        }
    }

    private func label(_ symbol: String, _ count: Int?, _ shade: Shade) -> some View {
        HStack(spacing: 3) {
            Image(sign: symbol).signedInRow(shade)
            if let count { Text(count, format: .number).monospacedDigit() }
        }
        .font(entries == nil ? .footnote : .title3)
        .foregroundStyle(shade.inWriting.inRow)
        .fixedSize()
    }

    private var spoken: String {
        let workers = coordinator?.openThreads ?? 0
        let isGoing = entries == nil && workers > 0
        return coordinator?.spoken(
            sign: entries?.first?.kind, hasNews: hasNews, isWorking: family.isWorking, words: words,
            workers: isGoing ? workers : 0, project: thread.projectName, water: nil) ?? words
    }
}

/// Projects of one kind often begin alike. That part is paler, so that one reads the rest.
struct CoordinatorName: View {
    @Environment(\.commonBeginning) private var beginning
    let name: String

    var body: some View {
        let cut = name.hasPrefix(beginning) && name.count > beginning.count ? beginning.count : 0
        Text("\(pale(name.prefix(cut)))\(Text(name.dropFirst(cut)).foregroundStyle(Shade.words.inRow))")
            .lineLimit(1)
    }

    private func pale(_ part: Substring) -> Text {
        Text(part).fontWeight(.regular).foregroundStyle(Shade.softWords.inRow)
    }
}

extension EnvironmentValues {
    /// With what many of the coordinators' names begin, such as "garden-".
    @Entry var commonBeginning = ""
}

extension [String] {
    /// The first word that at least four of these names have in common with its hyphen, and no
    /// other has more.
    var commonBeginning: String {
        let words = compactMap { name in name.firstIndex(of: "-").map { String(name[...$0]) } }
        let counts = Dictionary(words.map { ($0, 1) }, uniquingKeysWith: +)
        guard let most = counts.max(by: { ($0.value, $1.key) < ($1.value, $0.key) }), most.value > 3
        else { return "" }
        return most.key
    }
}

extension Coordinator {
    /// What its row says, and its card as well, for who can't see them.
    func spoken(
        sign: Attention.Entry.Kind?, hasNews: Bool, isWorking: Bool, words: String? = nil, workers: Int = 0,
        project: String, water: String?
    ) -> String {
        ([
            sign?.spoken, hasNews ? Word.unread : nil, isWorking ? Word.working : nil, words ?? headline,
            workers > 0 ? Word.workers(workers) : nil, project,
        ] + CoordinatorFigures(coordinator: self).others.map(\.spoken)
            + [water])
            .compactMap { $0 }.joined(separator: ", ")
    }
}
