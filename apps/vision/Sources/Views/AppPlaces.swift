import Observation

/// The four places the app is made of.
enum AppTab: String, CaseIterable, Identifiable, Sendable {
    case inbox, active, coordinators, search

    var id: Self { self }

    var title: String {
        switch self {
        case .inbox: "Inbox"
        case .active: "Active"
        case .coordinators: "Coordinators"
        case .search: "Search"
        }
    }

    var symbol: String {
        switch self {
        case .inbox: "tray.fill"
        case .active: "bubble.left.and.bubble.right.fill"
        case .coordinators: "point.3.filled.connected.trianglepath.dotted"
        case .search: "magnifyingglass"
        }
    }
}

/// Where a window is. Anything in it may ask to go elsewhere; the window's frame
/// shows it.
@MainActor
@Observable
final class AppPlaces {
    /// What a search begins with: "Snoozed", or a project's threads.
    enum Scope: Equatable, Sendable {
        case all, snoozed, settled, unread
        case project(id: String, name: String)
    }

    var tab = AppTab.inbox
    /// The thread open in each tab; none while its list shows.
    var threads: [AppTab: ThreadReference] = [:]
    /// The coordinator or thread whose things come first in the Inbox. The
    /// others stay behind them.
    var inboxFirst: ThreadReference?
    /// The entry to put in front there.
    var inboxEntry: Attention.Entry.ID?
    var scope = Scope.all
    /// Where going back from the Inbox leads, for who came from a thread.
    private(set) var origin: (tab: AppTab, thread: ThreadReference)?

    var thread: ThreadReference? { threads[tab] }

    func open(_ thread: ThreadReference) { threads[tab] = thread }

    /// From a thread to what it waits for.
    func showInbox(first thread: ThreadReference, entry: Attention.Entry.ID? = nil) {
        origin = threads[tab].map { (tab, $0) }
        threads[.inbox] = nil
        tab = .inbox
        inboxFirst = thread
        inboxEntry = entry
    }

    func goBack() {
        guard let origin else { return }
        self.origin = nil
        inboxFirst = nil
        threads[origin.tab] = origin.thread
        tab = origin.tab
    }

    /// The person chose a tab. The one they're in goes back to its list.
    func choose(_ tab: AppTab) {
        origin = nil
        if tab == self.tab { threads[tab] = nil }
        if tab != .inbox { inboxFirst = nil }
        self.tab = tab
    }

    func search(_ scope: Scope) {
        self.scope = scope
        threads[.search] = nil
        tab = .search
    }
}
