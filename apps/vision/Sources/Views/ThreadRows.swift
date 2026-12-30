import SwiftUI

/// A thread's line in the list, at its depth in the family.
struct ThreadListRow: Identifiable, Equatable {
    let family: ThreadFamily
    let depth: Int
    /// Whether its members are listed below it.
    let isOpen: Bool

    var id: String { family.id }

    /// A folded family speaks through its first thread.
    var state: ThreadSummary.State { isOpen ? family.thread.state : family.state }
    var isUnread: Bool { isOpen ? family.thread.isUnread : family.isUnread }

    static func rows(
        of families: [ThreadFamily], depth: Int = 0, isOpen: (ThreadFamily) -> Bool
    ) -> [ThreadListRow] {
        families.flatMap { family in
            let isFamilyOpen = !family.members.isEmpty && isOpen(family)
            let row = ThreadListRow(family: family, depth: depth, isOpen: isFamilyOpen)
            return [row]
                + (isFamilyOpen ? rows(of: family.members, depth: depth + 1, isOpen: isOpen) : [])
        }
    }

    /// The thread to go on with when this row's leaves with its family.
    static func next(after row: ThreadListRow, in rows: [ThreadListRow]) -> String? {
        guard let index = rows.firstIndex(where: { $0.id == row.id }) else { return nil }
        let following = rows[(index + 1)...].first { $0.depth <= row.depth }
        return following?.id ?? (index > 0 ? rows[index - 1].id : nil)
    }
}

/// A thread as Mail lists a message: what it's called and when it last had news,
/// and below, quieter, what else there is to know. Everything a row says comes
/// from bb; what waits for the person is said by the sign of the Inbox.
struct ThreadRow: View {
    enum Style: Equatable {
        /// Whom it works for.
        case plain
        /// What it does right now, and for how long.
        case working
    }

    @Environment(AppModel.self) private var model
    let row: ThreadListRow
    var style = Style.plain
    /// Whom it works for: a coordinator, or else a project.
    var place: String?
    /// What it waits for.
    var sign: Attention.Entry.Kind?
    /// Instead of the thread's own, for one with the words searched for.
    var title: AttributedString?
    /// Whether it has its picture before it.
    var hasTile = false
    /// Nil where its family isn't listed below it.
    let onFold: (() -> Void)?

    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.colorScheme) private var scheme
    @ScaledMetric(relativeTo: .body) private var indent = 12.0

    private var thread: ThreadSummary { row.family.thread }

    /// In an open family each thread speaks for itself.
    private var isWorking: Bool {
        style == .working && (row.isOpen ? thread.state == .running : row.family.isWorking)
    }

    /// The one of the family the row tells of.
    private var subject: ThreadSummary {
        isWorking && !row.isOpen ? row.family.worker : thread
    }

    var body: some View {
        HStack(spacing: 12) {
            if hasTile, !typeSize.isAccessibilitySize {
                ThreadTile(id: thread.id, name: thread.title, side: 30)
            }
            content.alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
        }
        .marksNews(row.isUnread)
        .padding(.vertical, 2)
        .frame(minHeight: RowSize.least, alignment: .center)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isStaticText)
        .accessibilityLabel(thread.title)
        .accessibilityValue(spoken)
        .overlay(alignment: isWorking ? .bottomTrailing : .trailing) { fold }
        // More would leave no room for the words.
        .padding(.leading, Double(min(row.depth, 2)) * indent)
        .task(id: isWorking && subject.id == thread.id ? thread.id : nil) {
            if isWorking, subject.id == thread.id {
                await model.board.news.followStep(of: thread.id)
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        if !isWorking {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    heading
                    line
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if hasFold { foldRoom }
            }
        } else {
            VStack(alignment: .leading, spacing: 2) {
                heading
                words
                if hasLine || hasFold {
                    HStack(spacing: 10) {
                        line.frame(maxWidth: .infinity, alignment: .leading)
                        if hasFold { foldRoom }
                    }
                }
            }
        }
    }

    // MARK: - What it's called and when

    private var heading: some View {
        let stands = isWorking || row.isUnread
        return ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                name.bold(stands).lineLimit(1)
                Spacer(minLength: 0)
                time
            }
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                name.bold(stands).lineLimit(2)
                Spacer(minLength: 0)
                time
            }
        }
    }

    private var name: Text {
        // The sign before its project says that it's a coordinator.
        let ownName = isCoordinator ? thread.title.withoutCoordinator : thread.title
        let words = Text(title ?? AttributedString(ownName)).foregroundStyle(Shade.words.inRow)
        // The sign stays with the last word.
        return sign.map { Text("\(words)\u{00A0}\(text(of: $0))") } ?? words
    }

    private func text(of sign: Attention.Entry.Kind) -> Text {
        guard let sign = sign.drawn(for: typeSize, in: scheme) else {
            return Text(Image(systemName: sign.symbol)).foregroundStyle(sign.shade.inRow)
        }
        return sign
    }

    @ViewBuilder
    private var time: some View {
        if let timeText {
            Text(timeText)
                .font(.subheadline)
                .monospacedDigit()
                .foregroundStyle(Shade.softWords.inRow)
                .fixedSize()
        }
    }

    private var timeText: String? {
        let now = model.board.time
        if isWorking { return subject.since.howLong(until: max(now, .now)) }
        // Its last news is from before it began to work.
        if row.state == .running { return nil }
        if sign != nil, let entry = model.board.waiting(in: thread.id).first { return entry.time(at: now) }
        return subject.time(at: now)
    }

    // MARK: - What else

    @ViewBuilder
    private var words: some View {
        if step != "" || tellsPlaceWithStep {
            // Whom it works for stays, however much there's to say before it.
            HStack(spacing: 0) {
                Text(step ?? " ")
                if let step, tellsPlaceWithStep, let placeText {
                    Text(step.isEmpty ? placeText : ", \(placeText)").layoutPriority(1)
                }
            }
            .font(.subheadline)
            .foregroundStyle(Shade.softWords.inRow)
            .lineLimit(1)
            .learnsNames(in: model.board.news.steps[subject.id])
        }
    }

    /// Of a family, which of its threads works.
    private var step: String? {
        if subject.id != thread.id { return subject.title }
        return model.board.news.steps[subject.id].map(model.board.told)
    }

    /// Large words need a line each.
    private var tellsPlaceWithStep: Bool { isWorking && !typeSize.isAccessibilitySize }

    private var pulls: [PullRequest] { model.board.pullRequests(of: thread) }

    private var hasLine: Bool {
        (placeText != nil && !tellsPlaceWithStep) || !pulls.isEmpty
    }

    @ViewBuilder
    private var line: some View {
        let pulls = pulls
        if hasLine {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { lineParts(pulls, showsStatus: pulls.count == 1) }
                HStack(spacing: 8) { lineParts(pulls, showsStatus: false) }
                VStack(alignment: .leading, spacing: 2) { lineParts(pulls, showsStatus: false) }
            }
        }
    }

    @ViewBuilder
    private func lineParts(_ pulls: [PullRequest], showsStatus: Bool) -> some View {
        if let placeText, !tellsPlaceWithStep {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                if let snooze {
                    ProgressRing(sign: .snooze(since: snooze.since, until: snooze.until)).imageScale(.small)
                } else if isCoordinator {
                    Image(systemName: Coordinator.symbol).imageScale(.small)
                }
                Text(placeText).lineLimit(1)
            }
            .font(.subheadline)
            .foregroundStyle(Shade.softWords.inRow)
        }
        ForEach(pulls) { PullRequestBadge(pull: $0, showsStatus: showsStatus) }
    }

    private var placeText: String? {
        [state, place, wakes].compactMap { $0 }.joined(separator: ", ").nonEmpty
    }

    /// What neither the time nor a sign says.
    private var state: String? {
        guard !isWorking else { return nil }
        let standing = ThreadSummary.Standing(kind: sign, state: row.state)
        if standing.isWorking { return Word.working }
        return sign == nil ? standing.word : nil
    }

    private var wakes: String? {
        snooze.map { $0.until.when(from: model.board.time) }
    }

    private var snooze: Decisions.Snooze? {
        row.family.shelf == .snoozed ? model.board.decisions?.snoozes[thread.id] : nil
    }

    private var isCoordinator: Bool { model.board.decisions?.coordinators[thread.id] != nil }

    // MARK: - Its family

    private var hasFold: Bool { onFold != nil && !row.family.members.isEmpty }

    private var foldLabel: FoldLabel {
        FoldLabel(count: row.family.count, isOpen: row.isOpen, saysMore: isWorking)
    }

    /// Keeps the button's place in the line; it's above it, larger than it looks.
    private var foldRoom: some View { foldLabel.hidden() }

    @ViewBuilder
    private var fold: some View {
        if hasFold, let onFold {
            FoldButton(count: row.family.count, isOpen: row.isOpen, action: onFold) { foldLabel }
                .padding(.vertical, 2)
        }
    }

    // MARK: - For who can't see it

    private var spoken: String {
        [
            sign?.spoken, row.isUnread ? Word.unread : nil, isWorking ? Word.working : nil,
            isWorking ? step?.nonEmpty : nil, state, place, wakes.map { "until \($0)" }, timeText,
        ].compactMap(\.self).joined(separator: ", ")
            + pulls.map { ", \($0.spoken)" }.joined()
    }
}

extension Attention.Entry.Kind {
    /// Its sign for among words, if it has a ground. There SwiftUI gives a symbol only one colour,
    /// whatever its own are, so it comes as a drawing.
    func drawn(for typeSize: DynamicTypeSize, in scheme: ColorScheme) -> Text? {
        guard let ink = shade.ink else { return nil }
        let traits = UITraitCollection(preferredContentSizeCategory: .init(typeSize))
        let colours = [ink, shade].map { UIColor($0.color(in: scheme)) }
        let look = UIImage.SymbolConfiguration(font: .preferredFont(forTextStyle: .body, compatibleWith: traits))
            .applying(UIImage.SymbolConfiguration(paletteColors: colours))
        guard let symbol = UIImage(systemName: symbol, withConfiguration: look) else { return nil }
        let drawing = UIGraphicsImageRenderer(size: symbol.size).image { _ in symbol.draw(at: .zero) }
        return Text(Image(uiImage: drawing).renderingMode(.original))
            .baselineOffset(-(symbol.baselineOffsetFromBottom ?? 0))
    }
}

enum RowSize {
    /// As large as a finger or a look needs it.
    #if os(visionOS)
        static let least = 60.0
    #else
        static let least = Reach.hand
    #endif
}

extension String {
    var nonEmpty: String? { isEmpty ? nil : self }

    /// "yesterday" where it begins a line.
    var capitalizedFirst: String { prefix(1).localizedUppercase + dropFirst() }
}

extension ThreadFamily {
    /// How many threads it has below the first.
    var count: Int { members.reduce(members.count) { $0 + $1.count } }
}

struct FoldLabel: View {
    let count: Int
    let isOpen: Bool
    /// Whether it's "5 more", or only the number beside a time.
    var saysMore = false

    var body: some View {
        HStack(spacing: 4) {
            Text(saysMore && !isOpen ? "\(count) more" : "\(count)").monospacedDigit()
            Image(systemName: "chevron.down")
                .imageScale(.small)
                .rotationEffect(.degrees(isOpen ? 180 : 0))
        }
        .font(.subheadline)
        .foregroundStyle(Shade.link.inRow)
        .fixedSize()
    }
}

/// Shows or folds the threads a thread started. It takes the room of its label
/// and can be touched further around it.
struct FoldButton<Label: View>: View {
    let count: Int
    let isOpen: Bool
    let action: () -> Void
    @ViewBuilder let label: Label

    var body: some View {
        label.hidden().overlay(alignment: .trailing) {
            Button(action: action) {
                label
                    .frame(minWidth: RowSize.least, minHeight: RowSize.least, alignment: .trailing)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .fixedSize()
            .accessibilityLabel(
                "\(isOpen ? "Hide" : "Show") \(Word.workers(count))")
        }
    }
}
