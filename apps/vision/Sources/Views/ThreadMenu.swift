import SwiftUI

/// What a list does with threads for its menus, swipes and buttons.
@MainActor
struct ThreadHand {
    let board: ThreadBoard
    @Binding var prompt: ThreadPrompt?
    /// The threads left the list; go on with the next.
    let onRemoval: ([ThreadSummary], String?) -> Void

    private var isSettling: Bool { board.decisions != nil }

    func ask(_ prompt: ThreadPrompt) { self.prompt = prompt }

    func perform(_ action: ThreadBoard.Action, on families: [ThreadFamily]) {
        let threads = families.map(\.thread)
        Task { await board.perform(on: threads) { _ in action } }
    }

    /// Reads a folded family's answers with it, or else it would stay unread.
    func setRead(_ isRead: Bool, _ families: [ThreadFamily]) {
        let threads =
            isRead ? families.flatMap(\.unreadThreads) : families.map(\.thread)
        Task { await board.perform(on: threads) { _ in isRead ? .markRead : .markUnread } }
    }

    /// As the plugin does it: its snooze takes the family along.
    func snooze(_ families: [ThreadFamily]) {
        let pulls = Dictionary(
            families.map { ($0.id, board.pullRequests(of: $0.thread).first?.url) }
        ) { first, _ in first }
        Task {
            await board.perform(on: families.map(\.thread)) {
                .quickSnooze(projectID: $0.projectID, pullRequest: pulls[$0.id] ?? nil)
            }
        }
    }

    /// Asks first when others would go along.
    func archive(_ families: [ThreadFamily], next: String?) {
        let threads = families.map(\.thread)
        Task {
            guard let children = await count(threads, for: .archive) else { return }
            if children > 0 || threads.count > 1 {
                prompt = .archive(threads, children: children, isSettling: isSettling, next: next)
            } else if await board.perform(on: threads, { _ in .archive }) {
                onRemoval(threads, next)
            }
        }
    }

    func delete(_ families: [ThreadFamily]) {
        let threads = families.map(\.thread)
        Task {
            guard let children = await count(threads, for: .delete) else { return }
            prompt = .delete(threads, children: children)
        }
    }

    private func count(_ threads: [ThreadSummary], for action: ThreadBoard.Action) async -> Int? {
        var sum = 0
        for thread in threads {
            guard let count = await board.childCount(of: thread, for: action) else { return nil }
            sum += count
        }
        return sum
    }
}

/// What holding a thread offers: what's done most as three signs on top, then the
/// web app's own thread actions and those of the Decisions plugin.
struct ThreadMenu: View {
    @Environment(AppModel.self) private var model
    @Environment(\.supportsMultipleWindows) private var supportsMultipleWindows
    @Environment(\.openURL) private var openURL
    let family: ThreadFamily
    let hand: ThreadHand
    let link: URL?
    let openInWindow: () -> Void
    /// Nil where several can't be selected.
    let select: (() -> Void)?
    /// The thread to go on with once this one is settled.
    let next: () -> String?

    private static let tomorrow = "Snooze until tomorrow"

    private var thread: ThreadSummary { family.thread }
    private var decisions: Decisions? { model.board.decisions }
    private var parking: ThreadShelf.Parking? { family.shelf.parking }
    private var isSettled: Bool { parking == .settled }

    var body: some View {
        ControlGroup {
            if !isSettled { ReadButton(family: family, hand: hand) }
            ParkingButtons(family: family, hand: hand, next: next)
        }
        if let decisions, parking == nil, family.isAtRest {
            // The plugin lets a thread rest longer each time it's back with nothing
            // new. For less than that there's tomorrow.
            let quick = QuickSnooze(thread, decisions: decisions, at: .now)
            if quick.title != Self.tomorrow {
                Button(Self.tomorrow, systemImage: "clock") {
                    hand.perform(
                        .snooze(until: QuickSnooze.morning(in: 1, from: .now)), on: [family])
                }
            }
        }
        Section {
            if !isSettled { PinButton(family: family, hand: hand) }
            if let select { Button("Select", systemImage: "checklist", action: select) }
            if let link {
                ShareLink(item: link)
                Button("Copy link", systemImage: "link") { UIPasteboard.general.url = link }
            }
            ForEach(model.board.pullRequests(of: thread)) { pull in
                Button("Open #\(String(pull.number))", systemImage: "arrow.triangle.pull") {
                    openURL(pull.url)
                }
            }
            if !isSettled {
                Button("Rename…", systemImage: "pencil") { hand.ask(.rename(thread)) }
                Button("Regenerate title", systemImage: "arrow.counterclockwise") {
                    hand.perform(.regenerateTitle, on: [family])
                }
                if decisions != nil, thread.parentID == nil { coordinatorToggle }
                if model.board.news.canSetLevels { NotificationPicker(families: [family]) }
            }
            if supportsMultipleWindows {
                Button(
                    "Open in new window", systemImage: "macwindow.badge.plus", action: openInWindow)
            }
        }
        Section {
            Button("Delete…", systemImage: "trash", role: .destructive) { hand.delete([family]) }
        }
    }

    private var coordinatorToggle: some View {
        let isOne = decisions?.coordinators[thread.id] != nil
        return Toggle(
            "Coordinator", systemImage: Coordinator.symbol,
            isOn: Binding { isOne } set: { hand.perform(.setCoordinator($0), on: [family]) })
    }
}

struct NotificationPicker: View {
    @Environment(AppModel.self) private var model
    let families: [ThreadFamily]

    var body: some View {
        Picker("Notifications", systemImage: "bell", selection: level) {
            ForEach(Loudness.allCases) { Text($0.title).tag(Optional($0)) }
        }
        .pickerStyle(.menu)
    }

    private var level: Binding<Loudness?> {
        let ids = families.map(\.id)
        return Binding {
            model.board.news.level(of: ids)
        } set: { level in
            guard let level else { return }
            Task {
                if let reason = await model.board.news.setLevel(level, of: ids) {
                    model.board.actionFailure = reason
                }
            }
        }
    }
}

struct ReadButton: View {
    let family: ThreadFamily
    let hand: ThreadHand

    var body: some View {
        Button(
            family.isUnread ? "Read" : "Unread",
            systemImage: family.isUnread ? "envelope.open" : "envelope.badge"
        ) { hand.setRead(family.isUnread, [family]) }
    }
}

struct PinButton: View {
    let family: ThreadFamily
    let hand: ThreadHand

    var body: some View {
        let isPinned = family.thread.isPinned
        Button(isPinned ? "Unpin" : "Pin", systemImage: isPinned ? "pin.slash" : "pin") {
            hand.perform(isPinned ? .unpin : .pin, on: [family])
        }
    }
}

/// Putting a thread away with the Decisions plugin, for a while or for good, and
/// taking it out again. Without the plugin there's only bb's archive.
private struct ParkingButtons: View {
    @Environment(AppModel.self) private var model
    let family: ThreadFamily
    let hand: ThreadHand
    let next: () -> String?

    var body: some View {
        switch family.shelf.parking {
        case .settled:
            UnsettleButton(family: family, hand: hand)
        case .snoozed:
            WakeButton(family: family, hand: hand)
            SettleButton(family: family, hand: hand, next: next)
        case nil:
            if model.board.decisions != nil { SnoozeButton(family: family, hand: hand) }
            SettleButton(family: family, hand: hand, next: next)
        }
    }
}

struct UnsettleButton: View {
    @Environment(AppModel.self) private var model
    let family: ThreadFamily
    let hand: ThreadHand

    var body: some View {
        Button(
            model.board.decisions == nil ? "Unarchive" : "Un-settle",
            systemImage: "arrow.uturn.backward"
        ) { hand.perform(.unarchive, on: [family]) }
    }
}

struct WakeButton: View {
    let family: ThreadFamily
    let hand: ThreadHand

    var body: some View {
        Button("Wake now", systemImage: "alarm") { hand.perform(.wake, on: [family]) }
    }
}

struct SnoozeButton: View {
    @Environment(AppModel.self) private var model
    let family: ThreadFamily
    let hand: ThreadHand

    var body: some View {
        let quick = model.board.decisions.map {
            QuickSnooze(family.thread, decisions: $0, at: .now)
        }
        Button("Snooze", systemImage: "clock") { hand.snooze([family]) }
            // What still works or asks can't be put off.
            .disabled(!family.isAtRest)
            .accessibilityLabel(quick?.title ?? "Snooze")
    }
}

struct SettleButton: View {
    @Environment(AppModel.self) private var model
    let family: ThreadFamily
    let hand: ThreadHand
    let next: () -> String?

    var body: some View {
        let isSettling = model.board.decisions != nil
        Button(
            isSettling ? "Settle" : "Archive", systemImage: isSettling ? "checkmark" : "archivebox"
        ) { hand.archive([family], next: next()) }
    }
}

/// Swiping a thread's row, for the actions used most. A full swipe does the first.
struct ThreadSwipeActions: ViewModifier {
    @Environment(AppModel.self) private var model
    let family: ThreadFamily
    let hand: ThreadHand?
    let next: () -> String?

    func body(content: Content) -> some View {
        if let hand { swipes(content, hand) } else { content }
    }

    private func swipes(_ content: Content, _ hand: ThreadHand) -> some View {
        content
            .swipeActions(edge: .leading) {
                if family.shelf.parking != .settled {
                    ReadButton(family: family, hand: hand).tint(.accentColor)
                    PinButton(family: family, hand: hand).tint(.orange)
                }
            }
            .swipeActions(edge: .trailing, allowsFullSwipe: canGo) {
                switch family.shelf.parking {
                case .settled, .snoozed:
                    ParkingButtons(family: family, hand: hand, next: next).tint(.indigo)
                case nil:
                    if model.board.decisions != nil, family.isAtRest {
                        SnoozeButton(family: family, hand: hand).tint(.indigo)
                    }
                    // A coordinator stays, so it isn't put away in passing.
                    if model.board.decisions?.coordinators[family.id] == nil {
                        SettleButton(family: family, hand: hand, next: next)
                            .tint(.green)
                    }
                }
            }
    }

    private var canGo: Bool { family.shelf.parking != nil || family.isAtRest }
}
