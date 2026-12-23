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

/// A thread as Mail lists a message: what it's called and when it last had
/// news, and below, quieter, what else there is to know.
struct ThreadRow: View {
    @Environment(AppModel.self) private var model
    let row: ThreadListRow
    let showsProject: Bool
    let onFold: () -> Void

    @ScaledMetric(relativeTo: .body) private var indent = 20.0

    private var thread: ThreadSummary { row.family.thread }

    var body: some View {
        let coordinator = model.board.decisions?.coordinators[thread.id]
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    title
                    if let coordinator {
                        Text(coordinator.headline ?? "No status yet")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    } else {
                        caption
                    }
                }
                if !row.family.members.isEmpty {
                    FoldButton(count: row.family.members.count, isOpen: row.isOpen, action: onFold)
                }
            }
            if let coordinator { CoordinatorFigures(coordinator: coordinator) }
        }
        .padding(.leading, Double(min(row.depth, 3)) * indent)
    }

    private var title: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            // Only what's up to the person has a sign.
            if row.state == .needsYou || row.state == .failed { StateBadge(state: row.state) }
            Text(thread.title)
                .fontWeight(row.isUnread ? .semibold : .regular)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            date
        }
    }

    // MARK: - When

    /// Nothing for a thread that runs: its last news is from before.
    @ViewBuilder
    private var date: some View {
        let now = model.board.time
        if row.family.shelf == .snoozed, let wakesAt {
            HStack(spacing: 3) {
                Image(systemName: "alarm").imageScale(.small)
                Text(wakesAt.countdown(from: now))
            }
            .modifier(DateStyle())
            .accessibilityElement()
            .accessibilityLabel("Wakes \(wakesAt.wakeTime(from: now))")
        } else if row.state != .running {
            Text((thread.archivedAt ?? thread.attentionAt).age(at: now))
                .modifier(DateStyle())
        }
    }

    private struct DateStyle: ViewModifier {
        func body(content: Content) -> some View {
            content
                .font(.subheadline)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .fixedSize()
        }
    }

    private var wakesAt: Date? { model.board.decisions?.snoozes[thread.id]?.until }

    // MARK: - What else

    @ViewBuilder
    private var caption: some View {
        let pulls = model.board.pullRequests(of: thread)
        let text = captionText
        if !text.isEmpty || !pulls.isEmpty {
            HStack(spacing: 8) {
                if !text.isEmpty {
                    Text(text)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                ForEach(pulls) { pull in
                    PullRequestBadge(pull: pull, showsStatus: pulls.count == 1).layoutPriority(1)
                }
            }
        }
    }

    /// The shelves of the plugin say how a thread stands already.
    private var captionText: String {
        let state =
            model.board.decisions == nil && thread.state != .idle ? thread.state.label : nil
        return [state, showsProject ? thread.projectName : nil]
            .compactMap { $0 }.joined(separator: " · ")
    }
}

/// Shows or folds the threads a thread started, as the arrow of a mailbox does
/// for the ones inside.
private struct FoldButton: View {
    let count: Int
    let isOpen: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text(count, format: .number).monospacedDigit().foregroundStyle(.secondary)
                Image(systemName: "chevron.right")
                    .imageScale(.small)
                    .fontWeight(.semibold)
                    .foregroundStyle(.tint)
                    .rotationEffect(.degrees(isOpen ? 90 : 0))
            }
            .font(.body)
            // As large as a finger or a look needs it.
            .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(
            "\(isOpen ? "Hide" : "Show") \(count) child thread\(count == 1 ? "" : "s")")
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
