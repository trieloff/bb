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

// MARK: - What can be done with one

extension ThreadHand {
    func read(_ family: ThreadFamily) -> Deed {
        let isUnread = family.isUnread
        return Deed(
            title: isUnread ? "Read" : "Unread", symbol: isUnread ? "envelope.open" : "envelope.badge"
        ) { setRead(isUnread, [family]) }
    }

    func pin(_ family: ThreadFamily) -> Deed {
        let isPinned = family.thread.isPinned
        return Deed(title: isPinned ? "Unpin" : "Pin", symbol: isPinned ? "pin.slash" : "pin") {
            perform(isPinned ? .unpin : .pin, on: [family])
        }
    }

    func snooze(_ family: ThreadFamily) -> Deed {
        let quick = board.decisions.map { QuickSnooze(family.thread, decisions: $0, at: .now) }
        // What still works or asks can't be put off.
        return Deed(
            title: "Snooze", symbol: "moon.zzz", spoken: quick?.title, isDisabled: !family.isAtRest
        ) { snooze([family]) }
    }

    /// - Parameter next: the thread to go on with once this one is settled.
    func settle(_ family: ThreadFamily, next: @escaping () -> String?) -> Deed {
        Deed(
            title: isSettling ? "Settle" : "Archive", symbol: isSettling ? "checkmark" : "archivebox"
        ) { archive([family], next: next()) }
    }

    func unsettle(_ family: ThreadFamily) -> Deed {
        Deed(title: isSettling ? "Un-settle" : "Unarchive", symbol: "arrow.uturn.backward") {
            perform(.unarchive, on: [family])
        }
    }

    func wake(_ family: ThreadFamily) -> Deed {
        Deed(title: "Wake now", symbol: "alarm") { perform(.wake, on: [family]) }
    }

    /// Putting a thread away with the Decisions plugin, for a while or for good, and
    /// taking it out again. Without the plugin there's only bb's archive.
    func park(_ family: ThreadFamily, next: @escaping () -> String?) -> [Deed] {
        switch family.shelf.parking {
        case .settled: [unsettle(family)]
        case .snoozed: [wake(family), settle(family, next: next)]
        case nil: (isSettling ? [snooze(family)] : []) + [settle(family, next: next)]
        }
    }

    /// Nil if the server has no plugin for it.
    func notifications(_ families: [ThreadFamily]) -> MenuPart? {
        guard board.news.canSetLevels else { return nil }
        let ids = families.map(\.id)
        let level = board.news.level(of: ids)
        let levels = Loudness.allCases.map { choice in
            MenuPart.deed(
                Deed(title: choice.title, isOn: choice == level) {
                    Task {
                        if let reason = await board.news.setLevel(choice, of: ids) {
                            board.actionFailure = reason
                        }
                    }
                })
        }
        return .menu(title: "Notifications", symbol: "bell", levels)
    }
}

/// Where a thread opens from its menu, besides the list.
@MainActor
struct ThreadExits {
    let link: URL?
    let openURL: (URL) -> Void
    /// Nil where there's only one window.
    let openInWindow: (() -> Void)?
}

extension ThreadHand {
    private static let tomorrow = "Snooze until tomorrow"

    /// What holding a thread offers: what's done most as three signs on top, then the
    /// web app's own thread actions and those of the Decisions plugin.
    /// - Parameters:
    ///   - select: nil where several can't be selected.
    ///   - next: the thread to go on with once this one is settled.
    func menu(
        for family: ThreadFamily, _ exits: ThreadExits, select: (() -> Void)?,
        next: @escaping () -> String?
    ) -> [MenuPart] {
        let isSettled = family.shelf.parking == .settled
        var parts: [MenuPart] = [
            .signs((isSettled ? [] : [read(family)]) + park(family, next: next))
        ]
        if let decisions = board.decisions, family.shelf.parking == nil, family.isAtRest {
            // The plugin lets a thread rest longer each time it's back with nothing
            // new. For less than that there's tomorrow.
            let quick = QuickSnooze(family.thread, decisions: decisions, at: .now)
            if quick.title != Self.tomorrow {
                parts.append(
                    .deed(
                        Deed(title: Self.tomorrow, symbol: "sun.max") {
                            let morning = QuickSnooze.morning(in: 1, from: .now)
                            perform(.snooze(until: morning), on: [family])
                        }))
            }
        }
        parts.append(.section(others(for: family, exits, select: select, isSettled: isSettled)))
        parts.append(
            .section([
                .deed(
                    Deed(title: "Delete…", symbol: "trash", isDestructive: true) { delete([family]) })
            ]))
        return parts
    }

    private func others(
        for family: ThreadFamily, _ exits: ThreadExits, select: (() -> Void)?, isSettled: Bool
    ) -> [MenuPart] {
        let thread = family.thread
        var parts: [MenuPart] = isSettled ? [] : [.deed(pin(family))]
        if let select {
            parts.append(.deed(Deed(title: "Select", symbol: "checkmark.circle") { select() }))
        }
        if let link = exits.link {
            parts.append(.share(link))
            parts.append(
                .deed(Deed(title: "Copy link", symbol: "link") { UIPasteboard.general.url = link }))
        }
        parts += board.pullRequests(of: thread).map { pull in
            .deed(
                Deed(title: "Open #\(String(pull.number))", symbol: pull.sign.symbol) {
                    exits.openURL(pull.url)
                })
        }
        if !isSettled {
            parts.append(.deed(Deed(title: "Rename…", symbol: "pencil") { ask(.rename(thread)) }))
            parts.append(
                .deed(
                    Deed(title: "Regenerate title", symbol: "arrow.clockwise") {
                        perform(.regenerateTitle, on: [family])
                    }))
            if let decisions = board.decisions, thread.parentID == nil {
                let isOne = decisions.coordinators[thread.id] != nil
                parts.append(
                    .deed(
                        Deed(title: "Coordinator", symbol: Coordinator.symbol, isOn: isOne) {
                            perform(.setCoordinator(!isOne), on: [family])
                        }))
            }
            if let notifications = notifications([family]) { parts.append(notifications) }
        }
        if let open = exits.openInWindow {
            parts.append(
                .deed(
                    Deed(title: "Open in new window", symbol: "macwindow.badge.plus") { open() }))
        }
        return parts
    }
}

/// A thread's menu for SwiftUI's.
struct ThreadMenu: View {
    @Environment(\.supportsMultipleWindows) private var supportsMultipleWindows
    @Environment(\.openURL) private var openURL
    let family: ThreadFamily
    let hand: ThreadHand
    let link: URL?
    let openInWindow: () -> Void
    let select: (() -> Void)?
    let next: () -> String?

    var body: some View {
        let exits = ThreadExits(
            link: link, openURL: { openURL($0) },
            openInWindow: supportsMultipleWindows ? openInWindow : nil)
        MenuParts(hand.menu(for: family, exits, select: select, next: next))
    }
}

struct NotificationPicker: View {
    let families: [ThreadFamily]
    let hand: ThreadHand

    var body: some View { MenuParts([hand.notifications(families)].compactMap(\.self)) }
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
                    DeedButton(deed: hand.read(family)).tint(.accentColor)
                    DeedButton(deed: hand.pin(family)).tint(.orange)
                }
            }
            .swipeActions(edge: .trailing, allowsFullSwipe: canGo) {
                switch family.shelf.parking {
                case .settled, .snoozed:
                    ForEach(hand.park(family, next: next)) { DeedButton(deed: $0) }.tint(.indigo)
                case nil:
                    if model.board.decisions != nil, family.isAtRest {
                        DeedButton(deed: hand.snooze(family)).tint(.indigo)
                    }
                    // A coordinator stays, so it isn't put away in passing.
                    if model.board.decisions?.coordinators[family.id] == nil {
                        DeedButton(deed: hand.settle(family, next: next)).tint(.green)
                    }
                }
            }
    }

    private var canGo: Bool { family.shelf.parking != nil || family.isAtRest }
}
