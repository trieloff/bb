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

/// Which sections and projects aren't the way they start out.
struct ListFolds: RawRepresentable, Equatable {
    var changed: Set<String> = []

    init() {}
    init(rawValue: String) { changed = Set(rawValue.split(separator: "\n").map(String.init)) }
    var rawValue: String { changed.sorted().joined(separator: "\n") }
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
        /// How its answer begins.
        case unread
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
    let onFold: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .body) private var indent = 12.0

    private var thread: ThreadSummary { row.family.thread }

    /// In an open family each thread speaks for itself.
    private var shown: Style {
        switch style {
        case .working where row.isOpen ? thread.state == .running : row.family.isWorking: .working
        case .unread where row.isUnread: .unread
        default: .plain
        }
    }

    /// The one of the family the row tells of.
    private var subject: ThreadSummary {
        guard !row.isOpen else { return thread }
        return switch shown {
        case .plain: thread
        case .working: row.family.worker
        case .unread: row.family.speaker
        }
    }

    var body: some View {
        content
            .padding(.vertical, 2)
            .frame(minHeight: RowSize.least, alignment: .center)
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isStaticText)
            .accessibilityLabel(thread.title)
            .accessibilityValue(spoken)
            .overlay(alignment: shown == .plain ? .trailing : .bottomTrailing) { fold }
            // More would leave no room for the words.
            .padding(.leading, Double(min(row.depth, 2)) * indent)
            .task(id: task) { await follow() }
    }

    @ViewBuilder
    private var content: some View {
        if shown == .plain {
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
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                name.lineLimit(1)
                Spacer(minLength: 0)
                time
            }
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                name.lineLimit(2)
                Spacer(minLength: 0)
                time
            }
        }
    }

    private var name: some View {
        // The sign before its project says that it's a coordinator.
        let ownName = isCoordinator ? thread.title.withoutCoordinator : thread.title
        let words = Text(title ?? AttributedString(ownName))
        // The sign stays with the last word.
        return (sign.map { Text("\(words)\u{00A0}\(text(of: $0))") } ?? words)
            .fontWeight(shown == .plain && !row.isUnread ? .regular : .semibold)
    }

    private func text(of sign: Attention.Entry.Kind) -> Text {
        Text(Image(systemName: sign.symbol)).foregroundStyle(sign.shade.inRow)
    }

    @ViewBuilder
    private var time: some View {
        if let timeText {
            Text(timeText)
                .font(.subheadline)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .fixedSize()
        }
    }

    private var timeText: String? {
        let now = model.board.time
        if shown == .working { return subject.since.span(until: max(now, .now)) }
        // Its last news is from before it began to work.
        if row.state == .running { return nil }
        return (subject.archivedAt ?? subject.attentionAt).moment(from: now).capitalizedFirst
    }

    // MARK: - What else

    @ViewBuilder
    private var words: some View {
        switch shown {
        case .plain: EmptyView()
        case .working:
            if step != "" {
                // Whom it works for stays, however much there's to say before it.
                HStack(spacing: 0) {
                    Text(step ?? " ")
                    if step != nil, tellsPlaceWithStep, let placeText {
                        Text(", \(placeText)").layoutPriority(1)
                    }
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }
        case .unread:
            let answer = model.board.news.answer(of: subject)
            // Room for it, so that nothing jumps when it comes.
            if answer != "" {
                Text(answer ?? " ")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(2, reservesSpace: answer == nil)
            }
        }
    }

    /// Of a family, which of its threads works.
    private var step: String? {
        if subject.id != thread.id { return subject.title }
        return model.board.news.steps[subject.id]
    }

    /// Large words need a line each.
    private var tellsPlaceWithStep: Bool {
        shown == .working && step != "" && !typeSize.isAccessibilitySize
    }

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
                if let symbol = placeSymbol {
                    Image(systemName: symbol).imageScale(.small)
                }
                Text(placeText).lineLimit(1)
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
        }
        ForEach(pulls) { PullRequestBadge(pull: $0, showsStatus: showsStatus) }
    }

    private var placeText: String? {
        [state, place, wakes].compactMap { $0 }.joined(separator: ", ").nonEmpty
    }

    /// What neither the time nor a sign says.
    private var state: String? {
        guard sign == nil, shown != .working else { return nil }
        return switch row.state {
        case .needsYou, .failed: row.state.label
        case .running: "Working"
        case .unread, .idle: nil
        }
    }

    private var wakes: String? {
        guard row.family.shelf == .snoozed,
            let until = model.board.decisions?.snoozes[thread.id]?.until
        else { return nil }
        return "until \(until.wakeTime(from: model.board.time))"
    }

    private var placeSymbol: String? {
        if wakes != nil { return "clock" }
        return isCoordinator ? AppTab.coordinators.symbol : nil
    }

    private var isCoordinator: Bool { model.board.decisions?.coordinators[thread.id] != nil }

    // MARK: - Its family

    private var hasFold: Bool { !row.family.members.isEmpty }

    private var foldLabel: FoldLabel {
        FoldLabel(count: row.family.count, isOpen: row.isOpen, saysMore: shown != .plain)
    }

    /// Keeps the button's place in the line; it's above it, larger than it looks.
    private var foldRoom: some View { foldLabel.hidden() }

    @ViewBuilder
    private var fold: some View {
        if hasFold {
            FoldButton(count: row.family.count, isOpen: row.isOpen, action: onFold) { foldLabel }
                .padding(.vertical, 2)
        }
    }

    // MARK: - For who can't see it

    private var spoken: String {
        let answer = shown == .unread ? model.board.news.answer(of: subject) : nil
        return [
            sign?.spoken, row.isUnread ? "Unread" : nil,
            shown == .working ? "Working" : nil, shown == .working ? step?.nonEmpty : nil, answer?.nonEmpty, placeText, timeText,
        ].compactMap { $0 }.joined(separator: ", ")
            + pulls.map { ", \($0.spoken)" }.joined()
    }

    // MARK: - What the list doesn't have

    private struct Following: Equatable {
        let style: Style
        let id: String
        let date: Date
    }

    private var task: Following {
        Following(
            style: shown, id: subject.id, date: shown == .unread ? subject.attentionAt : .distantPast)
    }

    private func follow() async {
        switch shown {
        case .plain: break
        case .working:
            if subject.id == thread.id { await model.board.news.followStep(of: subject.id) }
        case .unread: await model.board.news.readAnswer(of: subject)
        }
    }
}

enum RowSize {
    /// As large as a finger or a look needs it.
    #if os(visionOS)
        static let least = 60.0
    #else
        static let least = 44.0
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
        .font(.subheadline.weight(.medium))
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
                "\(isOpen ? "Hide" : "Show") \(count) child thread\(count == 1 ? "" : "s")")
        }
    }
}

/// A part of the list under a heading: a shelf, or a project on one.
struct ListSection<Rows: View>: View {
    enum Level {
        case shelf
        /// Only the name of a shelf, close above its projects.
        case heading
        case project
    }

    private let title: String
    private let level: Level
    private let folded: [ThreadShelves.Group]
    /// Nil for one that doesn't fold.
    private let isOpen: Binding<Bool>?
    private let rows: Rows

    init(
        _ title: String, level: Level = .shelf, folded: [ThreadShelves.Group],
        isOpen: Binding<Bool>?, @ViewBuilder rows: () -> Rows
    ) {
        self.title = title
        self.level = level
        self.folded = folded
        self.isOpen = isOpen
        self.rows = rows()
    }

    var body: some View {
        Group {
            if let isOpen {
                Section(isExpanded: isOpen) {
                    rows
                } header: {
                    heading(isOpen: isOpen.wrappedValue)
                }
            } else {
                Section { rows } header: { heading(isOpen: true) }
            }
        }
        .listSectionSpacing(level == .heading ? .custom(0) : .compact)
    }

    private func heading(isOpen: Bool) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(level == .project ? .subheadline.weight(.medium) : .title3.weight(.semibold))
                // A heading is secondary by itself, so a style would add to that.
                .foregroundStyle(level == .project ? Color.secondary : Color.primary)
                .lineLimit(1)
            if !isOpen { FoldedCount(folded) }
        }
        .textCase(nil)
    }
}

/// How many families are folded away, and how many of those need the person.
struct FoldedCount: View {
    private let total: Int
    private let needing: Int

    init(_ groups: [ThreadShelves.Group]) {
        let families = groups.flatMap(\.families)
        total = families.count
        // What was put away isn't waiting for anyone, and an unread report is
        // the normal state of a coordinator.
        needing = families.count {
            $0.shelf.parking == nil && !$0.shelf.isOfCoordinators && $0.needsAttention
        }
    }

    var body: some View {
        HStack(spacing: 3) {
            if needing > 0 {
                Text(needing, format: .number).readableForeground(.orange)
                Text(verbatim: "/")
            }
            Text(total, format: .number)
        }
        .font(.subheadline)
        .monospacedDigit()
        .foregroundStyle(.secondary)
        .accessibilityElement()
        .accessibilityLabel(
            "\(total) thread\(total == 1 ? "" : "s")"
                + (needing > 0 ? ", \(needing) for you" : ""))
    }
}
