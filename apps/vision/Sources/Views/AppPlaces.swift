import Foundation
import Observation

/// The four places the app is made of.
enum AppTab: String, CaseIterable, Codable, Identifiable, Sendable {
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
    enum Scope: Hashable, Sendable {
        case all, open, snoozed, settled, unread
        case project(id: String, name: String)
    }

    /// A place in the window that can have the page.
    enum Pane: Equatable {
        /// A thread open in a tab.
        case thread(AppTab, ThreadReference)
        /// The sheet over the tabs.
        case sheet
    }

    var tab: AppTab {
        didSet {
            if tab != oldValue { keepThread(from: oldValue) }
            settle()
        }
    }
    /// The last one that's not the Inbox.
    @ObservationIgnored private var lastList: AppTab?
    /// The thread open in each tab; none while its list shows. Beside a list there's
    /// room for one, which stays while the person goes from list to list.
    var threads: [AppTab: ThreadReference] = [:] {
        didSet {
            trails = trails.filter { threads[$0.key] != nil }
            settle()
        }
    }
    /// The threads that led to the one open, by links from one to the next.
    private var trails: [AppTab: [ThreadReference]] = [:]
    /// The coordinator or thread whose things come first in the Inbox. The
    /// others stay behind them.
    var inboxFirst: ThreadReference?
    /// The entry to put in front there.
    var inboxEntry: Attention.Entry.ID?
    var scope = Scope.all
    /// Whether the person asked for the search field, which takes it back once
    /// it has the focus.
    var wantsSearchField = false
    /// Where going back from the Inbox leads, for who came from a thread.
    private(set) var origin: (tab: AppTab, thread: ThreadReference)?

    /// The page in the sheet over the tabs: "/" for a new thread, "/settings",
    /// or a plugin's.
    var page: String? {
        didSet {
            if page == nil, oldValue != nil, isSheetOpen { isSheetClosing = true }
            settle()
        }
    }
    private var isSheetOpen = false
    /// The sheet keeps the page until it's out of view.
    private(set) var isSheetClosing = false

    /// Whether what there is to know about the thread shows: beside it until the
    /// person closes that, also the next time, or over it for now.
    var showsDetails: Bool {
        get { hasRoomForDetails ? keepsDetails : opensDetails }
        set {
            if hasRoomForDetails {
                keepsDetails = newValue
                settings.set(newValue, forKey: Self.detailsKey)
            } else {
                opensDetails = newValue
                if newValue { opensList = false }
            }
        }
    }
    /// Whether there's room for it beside the thread on show.
    var hasRoomForDetails = false { didSet { if hasRoomForDetails { opensDetails = false } } }
    /// Whether the page's right panel has the column of the details. There's room
    /// for one of them: beside both, the page would lay the panel over the messages.
    private(set) var panelHasColumn = false
    @ObservationIgnored private var isOpeningPanel = false
    private var keepsDetails: Bool
    private var opensDetails = false
    @ObservationIgnored private let settings: UserDefaults
    private static let detailsKey = "showsDetails"
    /// Whether a list and its thread come one after the other.
    var isStacked = true { didSet { settle() } }
    /// Where the bar over the thread or the card ends in the window.
    var barEnd = 0.0
    /// Whether the list shows where it's beside the thread, or over it for now.
    var showsList: Bool {
        get { coversThread ? opensList : keepsList }
        set {
            if coversThread {
                opensList = newValue
                if newValue { opensDetails = false }
            } else {
                keepsList = newValue
            }
        }
    }
    private var keepsList = true
    private var opensList = false
    /// Whether the list with its tabs and the details float over the window, as on
    /// an iPad.
    private(set) var hasFloatingSidebars = false
    /// Whether those cover the thread, as the window has no room beside it. Then
    /// there's one at a time, for as long as it's needed.
    var coversThread: Bool { hasFloatingSidebars && !hasRoomForDetails }
    /// Whether the Inbox has threads beside its list rather than cards, each with
    /// what it waits for above its message box.
    var answersInThreads = false
    /// Whether the thread open in the Inbox is there by itself, rather than opened
    /// from a page that's still behind it.
    private(set) var isInboxInThread = true
    /// Who has the page. Nobody else may take it from there, and once nothing
    /// shows it, it stays until it's out of view.
    private(set) var holder: Pane?

    /// Where to go from a window without tabs: the main one has them.
    enum Visit: Equatable {
        case inbox(first: ThreadReference, entry: Attention.Entry.ID?)
        case search(Scope)
    }
    @ObservationIgnored var goesElsewhere: ((Visit) -> Void)?

    init(tab: AppTab = .inbox, settings: UserDefaults = .standard) {
        self.tab = tab
        self.settings = settings
        keepsDetails = settings.object(forKey: Self.detailsKey) as? Bool ?? true
    }

    var thread: ThreadReference? { threads[tab] }

    /// Whether a tab is the one in view, with a thread open in it.
    func isOnShow(in tab: AppTab) -> Bool { self.tab == tab && thread != nil }

    /// What the page should be on; nil while that doesn't matter.
    var wanted: String? { isSheetClosing ? nil : page ?? thread?.path }

    private func settle() {
        let next: Pane? =
            if page != nil || isSheetClosing {
                .sheet
            } else if let thread {
                .thread(tab, thread)
            } else {
                holder
            }
        if next != holder { holder = next }
    }

    // MARK: - The page's right panel

    /// Has the details make way where they're a column, and tells `open` whether
    /// the page gets wider by that.
    func openPanel(_ open: (_ isWidening: Bool) async -> Bool) async -> Bool {
        guard hasRoomForDetails, !panelHasColumn else { return await open(false) }
        isOpeningPanel = true
        panelHasColumn = true
        let isOpen = await open(keepsDetails)
        isOpeningPanel = false
        panelHasColumn = isOpen
        return isOpen
    }

    /// The page opened or closed it, as for a file that a message links to.
    func panelDidChange(isOpen: Bool) {
        if !isOpeningPanel { panelHasColumn = isOpen && hasRoomForDetails }
    }

    // MARK: - Sidebars

    /// Has the sidebars float, with room beside the thread or not.
    func floatSidebars(beside hasRoom: Bool) {
        hasFloatingSidebars = true
        hasRoomForDetails = hasRoom
        opensDetails = false
        opensList = !hasRoom && thread == nil && tab != .inbox
    }

    func dockSidebars() { hasFloatingSidebars = false }

    /// Something was chosen, or the person is done with them.
    func uncoverThread() {
        guard coversThread else { return }
        opensList = false
        opensDetails = false
    }

    // MARK: - Going places

    func open(_ thread: ThreadReference) {
        trails[tab] = nil
        threads[tab] = thread
        uncoverThread()
    }

    /// Has a thread beside the Inbox's list, or nothing, whichever tab shows.
    func putBesideInbox(_ thread: ThreadReference?) {
        isInboxInThread = thread != nil
        guard path(in: .inbox) != (thread.map { [$0] } ?? []) else { return }
        trails[.inbox] = nil
        threads[.inbox] = thread
    }

    /// Has the thread beside one list stay beside the next. The Inbox has threads of
    /// its own, and gives way to the one before when the person is done there.
    private func keepThread(from old: AppTab) {
        if old != .inbox { lastList = old }
        guard !isStacked, tab != .inbox else { return }
        let source = lastList.flatMap { threads[$0] == nil ? nil : $0 } ?? old
        guard source != tab, threads[source] != nil || source != .inbox else { return }
        let trail = trails[source]
        threads[tab] = threads[source]
        trails[tab] = trail
    }

    /// Goes on to what a thread links to, with a way back to it.
    func follow(_ thread: ThreadReference) {
        if let current = threads[tab], current.threadID != thread.threadID {
            trails[tab, default: []].append(current)
        }
        threads[tab] = thread
    }

    /// Shows a thread asked for from outside of the tabs: the Inbox is for what
    /// waits, so it opens in the one that lists it.
    func reveal(_ thread: ThreadReference, isCoordinator: Bool) {
        page = nil
        guard self.thread?.threadID != thread.threadID else { return }
        origin = nil
        if tab == .inbox { tab = isCoordinator ? .coordinators : .active }
        open(thread)
    }

    /// Back to the tab's list.
    func leave() {
        trails[tab] = nil
        threads[tab] = nil
        opensDetails = false
        opensList = coversThread
    }

    /// From a thread to what it waits for.
    func showInbox(first thread: ThreadReference, entry: Attention.Entry.ID? = nil) {
        if let goesElsewhere { return goesElsewhere(.inbox(first: thread, entry: entry)) }
        origin = threads[tab].map { (tab, $0) }
        if !answersInThreads { threads[.inbox] = nil }
        tab = .inbox
        inboxFirst = thread
        inboxEntry = entry
        uncoverThread()
    }

    func goBack() {
        guard let origin else { return }
        self.origin = nil
        inboxFirst = nil
        threads[origin.tab] = origin.thread
        tab = origin.tab
        uncoverThread()
    }

    /// The person chose a tab. The one they're in goes back to its list.
    func choose(_ tab: AppTab) {
        origin = nil
        if tab == self.tab {
            // Beside its list a thread is in nobody's way.
            if isStacked || tab == .inbox && !answersInThreads { leave() }
            // Back from what the thread there led to.
            if tab == .inbox, let first = path(in: tab).first { open(first) }
            showsList = true
        }
        if tab != .inbox { inboxFirst = nil }
        self.tab = tab
    }

    func search(_ scope: Scope) {
        if let goesElsewhere { return goesElsewhere(.search(scope)) }
        self.scope = scope
        threads[.search] = nil
        tab = .search
        showsList = true
    }

    /// To the search field, whatever tab shows.
    func askForSearch() {
        if isStacked { threads[.search] = nil }
        showsList = true
        tab = .search
        wantsSearchField = true
    }

    func go(on visit: Visit) {
        page = nil
        switch visit {
        case .inbox(let thread, let entry): showInbox(first: thread, entry: entry)
        case .search(let scope): search(scope)
        }
    }

    // MARK: - For the frame

    /// A tab's threads from the first to the one open.
    func path(in tab: AppTab) -> [ThreadReference] {
        guard let thread = threads[tab] else { return [] }
        return (trails[tab] ?? []) + [thread]
    }

    /// The person went back.
    func setPath(_ path: [ThreadReference], in tab: AppTab) {
        guard path != self.path(in: tab) else { return }
        trails[tab] = path.dropLast()
        threads[tab] = path.last
        if path.isEmpty { opensDetails = false }
    }

    func sheetDidOpen() { isSheetOpen = true }

    func sheetDidClose() {
        isSheetOpen = false
        isSheetClosing = false
        settle()
    }

    // MARK: - Across launches

    private struct Kept: Codable {
        let server: String
        let tab: AppTab
        let threads: [String: ThreadReference]
    }

    func kept(for server: String) -> String {
        let threads = Dictionary(uniqueKeysWithValues: threads.map { ($0.key.rawValue, $0.value) })
        let data = try? JSONEncoder().encode(Kept(server: server, tab: tab, threads: threads))
        return data.map { String(decoding: $0, as: UTF8.self) } ?? ""
    }

    /// Begins where the window was left, if that was at the same server.
    convenience init(kept: String, for server: String) {
        let kept = try? JSONDecoder().decode(Kept.self, from: Data(kept.utf8))
        guard let kept, kept.server == server else {
            self.init()
            return
        }
        self.init(tab: kept.tab)
        for (name, thread) in kept.threads { AppTab(rawValue: name).map { threads[$0] = thread } }
    }
}
