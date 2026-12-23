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

struct ThreadRow: View {
    @Environment(AppModel.self) private var model
    let row: ThreadListRow
    let showsProject: Bool
    let onFold: () -> Void
    let openInWindow: () -> Void

    @ScaledMetric(relativeTo: .body) private var indent = 22.0

    private var thread: ThreadSummary { row.family.thread }

    var body: some View {
        let coordinator = model.board.decisions?.coordinators[thread.id]
        HStack(spacing: 12) {
            StateBadge(state: row.state)
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(thread.title)
                        .fontWeight(row.isUnread ? .semibold : .regular)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    date
                }
                if let coordinator {
                    CoordinatorDetails(coordinator: coordinator)
                } else {
                    caption
                }
            }
            if !row.family.members.isEmpty {
                FoldButton(count: row.family.members.count, isOpen: row.isOpen, action: onFold)
            }
            #if os(visionOS)
                Button(
                    "Open in its own window", systemImage: "macwindow.badge.plus",
                    action: openInWindow
                )
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .buttonBorderShape(.circle)
                .help("Open in its own window")
            #endif
        }
        .padding(.leading, Double(min(row.depth, 3)) * indent)
        .frame(minHeight: ThreadSidebar.rowHeight)
        .padding(.vertical, coordinator == nil ? 0 : 3)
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
                .font(.caption)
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
                        .font(.caption)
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

/// Shows or folds the threads a thread started.
private struct FoldButton: View {
    let count: Int
    let isOpen: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Text(count, format: .number).monospacedDigit()
                FoldChevron(isOpen: isOpen)
            }
            .font(.caption.weight(.medium))
            .padding(.horizontal, 8)
            .frame(minHeight: 26)
            .foregroundStyle(.secondary)
            .background(.fill.tertiary, in: .capsule)
            // As large as a finger needs it, without spreading the row.
            .padding(.vertical, 9)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(
            "\(isOpen ? "Hide" : "Show") \(count) child thread\(count == 1 ? "" : "s")")
    }
}

private struct FoldChevron: View {
    let isOpen: Bool

    var body: some View {
        Image(systemName: "chevron.right")
            .imageScale(.small)
            .rotationEffect(.degrees(isOpen ? 90 : 0))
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
        .font(.caption.weight(.medium))
        .monospacedDigit()
        .foregroundStyle(.secondary)
        .accessibilityElement()
        .accessibilityLabel(
            "\(total) thread\(total == 1 ? "" : "s")"
                + (needing > 0 ? ", \(needing) for you" : ""))
    }
}

/// The name of a project above its threads on a shelf, to fold them.
struct ProjectHeader: View {
    let group: ThreadShelves.Group
    @Binding var isOpen: Bool

    var body: some View {
        Button {
            withAnimation { isOpen.toggle() }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "folder").imageScale(.small)
                Text(group.name ?? "").lineLimit(1)
                FoldChevron(isOpen: isOpen).foregroundStyle(.tertiary)
                Spacer(minLength: 0)
                if !isOpen { FoldedCount([group]) }
            }
            .font(.subheadline.weight(.medium))
            .foregroundStyle(.secondary)
            .frame(minHeight: ThreadSidebar.rowHeight)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(.isHeader)
        .accessibilityValue(isOpen ? "Expanded" : "Collapsed")
        .accessibilityIdentifier("project-\(group.id)")
    }
}
