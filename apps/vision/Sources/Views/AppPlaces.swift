import Foundation
import Observation

/// The four places the app is made of.
enum AppTab: String, CaseIterable, Codable, Identifiable, Sendable {
    case inbox, work, projects, search

    var id: Self { self }

    var title: String {
        switch self {
        case .inbox: "Inbox"
        case .work: "Work"
        case .projects: "Projects"
        case .search: Self.hasFieldApart ? "All Threads" : "Search"
        }
    }

    var symbol: String {
        switch self {
        case .inbox: "tray"
        case .work: "gearshape"
        case .projects: "folder"
        case .search: Self.hasFieldApart ? "list.bullet" : "magnifyingglass"
        }
    }

    /// Whether the field to search in is there whatever the tab, as in a Mac's sidebar.
    #if targetEnvironment(macCatalyst)
        static let hasFieldApart = true
    #else
        static let hasFieldApart = false
    #endif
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
            if tab != .search { searchedFrom = nil }
            settle()
        }
    }
    /// Where the person was as they began to search, for as long as they do. Nil if they had
    /// chosen all threads themselves.
    private(set) var searchedFrom: AppTab?
    /// What was open then.
    @ObservationIgnored private var openBeforeSearch: ThreadReference?
    /// Whether the Inbox has a thread in place of its card, not on top of it: one that was found,
    /// for as long as there's one. The navigation keeps its first screen then. With the card as a
    /// new one it would take away the thread that comes along with that.
    private(set) var hasFoundInInbox = false
    /// The last one that's not the Inbox.
    @ObservationIgnored private var lastList: AppTab?
    /// The thread open in each tab; none while its list shows. Beside a list there's
    /// room for one, which stays while the person goes from list to list.
    var threads: [AppTab: ThreadReference] = [:] {
        didSet {
            trails = trails.filter { threads[$0.key] != nil }
            if hasFoundInInbox, threads[.inbox] == nil { hasFoundInInbox = false }
            if let card, path(in: .projects).first?.threadID != card { self.card = nil }
            settle()
        }
    }
    /// The coordinator whose thread grew out of its card, for as long as it's open or on the way
    /// to the one that is.
    private(set) var card: String?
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
    /// Whether a folder is being chosen for a new project.
    var isAddingProject = false
    /// The button in a bar that was pressed last, for a sheet to grow out of.
    @ObservationIgnored var pressed: BarPress?
    private var isSheetOpen = false
    /// The sheet keeps the page until it's out of view.
    private(set) var isSheetClosing = false

    /// Whether what there is to know about the thread shows: beside it until the
    /// person closes that, also the next time, or over it for now.
    var showsDetails: Bool {
        get {
            #if targetEnvironment(macCatalyst)
                // They're beside every thread there.
                true
            #else
                hasRoomForDetails ? keepsDetails : opensDetails
            #endif
        }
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
    private var keepsDetails: Bool
    private var opensDetails = false
    @ObservationIgnored private let settings: UserDefaults
    private static let detailsKey = "showsDetails"
    /// Whether a list and its thread come one after the other.
    var isStacked = true { didSet { settle() } }
    /// How the window is folded, on an iPhone Duo.
    var pose: Fold.Direction?
    /// Whether a talk has the flat half while it stands like a laptop. All else has the upper
    /// half then, with nothing dividing that.
    var hasTalkBelow = false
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
    /// The same as it's left where there's room for it beside the thread.
    var keepsList = true
    private var opensList = false
    /// Whether the list with its tabs and the details float over the window, as on
    /// an iPad.
    private(set) var hasFloatingSidebars = false
    /// Where the list is on an open iPhone Duo. Nil on all other devices, and once it's closed.
    private(set) var listPlace: ListPlace?
    /// Whether those cover the thread, as the window has no room beside it. Then
    /// there's one at a time, for as long as it's needed.
    var coversThread: Bool { hasFloatingSidebars && !hasRoomForDetails || listPlace == .over }
    /// Whether the Inbox has threads beside its list rather than cards, each with
    /// what it waits for in its message box.
    var answersInThreads = false
    /// The thread of what's chosen in the Inbox's list. Nil if that has a page instead,
    /// which stays behind a thread opened from it.
    private var chosenInInbox: ThreadReference?
    private(set) var isInboxInThread = true
    /// Whether another thread is in place of what's chosen in the Inbox's list.
    var isInboxAway: Bool { path(in: .inbox) != (chosenInInbox.map { [$0] } ?? []) }
    /// The thread of the card in front in the Inbox, where it has cards.
    var cardInInbox: ThreadReference?
    /// Which of the thread's things is in front there.
    var entryInInbox: Attention.Entry.ID?
    /// Whether the card in front there is the one with the loose ends.
    var hasLooseEnds = false
    /// Who has the page. Nobody else may take it from there, and once nothing
    /// shows it, it stays until it's out of view.
    private(set) var holder: Pane?

    /// Where to go from a window without tabs: the main one has them.
    enum Visit: Equatable {
        case inbox(first: ThreadReference, entry: Attention.Entry.ID?)
        case search(Scope)
        case tab(AppTab)
    }
    @ObservationIgnored var goesElsewhere: ((Visit) -> Void)?

    /// The way through what the window has shown.
    private(set) var journey = Journey()
    /// Puts in front in the Inbox what was there at a stop, or something else its thread
    /// waits for, and says whether there's any.
    @ObservationIgnored var chooseInInbox: ((Journey.Stop) -> Bool)?
    /// Whether the palette lies over the window.
    var showsPalette = false
    /// Has the search look for something, with nothing to narrow it down.
    @ObservationIgnored var looksFor: ((String) -> Void)?

    init(tab: AppTab = .inbox, settings: UserDefaults = .standard) {
        self.tab = tab
        self.settings = settings
        keepsDetails = settings.object(forKey: Self.detailsKey) as? Bool ?? true
    }

    var thread: ThreadReference? { threads[tab] }

    /// Whether something that waits is in front in the Inbox, with all its answers.
    func shows(_ entry: Attention.Entry.ID) -> Bool {
        tab == .inbox && thread == nil && entryInInbox == entry
    }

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

    // MARK: - Sidebars

    @ObservationIgnored private var toggles: [ReferenceWritableKeyPath<AppPlaces, Bool>: ContinuousClock.Instant] = [:]

    /// Flips one of them, but only once while its key is held. The system presses such a key
    /// again after 0.4 seconds and then every tenth of one.
    func toggle(
        _ sidebar: ReferenceWritableKeyPath<AppPlaces, Bool>, at time: ContinuousClock.Instant = .now
    ) {
        let last = toggles[sidebar]
        toggles[sidebar] = time
        guard last.map({ time - $0 > .seconds(0.5) }) ?? true else { return }
        self[keyPath: sidebar].toggle()
        // Showing it may take longer than that.
        Task {
            try? await Task.sleep(for: .milliseconds(50))
            toggles[sidebar] = .now
        }
    }

    /// What the palette's keys do. Elsewhere than on a Mac they only open it, as the palette's
    /// own field has them before this once it's there.
    func pressPalette() {
        #if targetEnvironment(macCatalyst)
            toggle(\.showsPalette)
        #else
            showsPalette = true
        #endif
    }

    /// Has the sidebars float, with room beside the thread or not.
    func floatSidebars(beside hasRoom: Bool) {
        hasFloatingSidebars = true
        hasRoomForDetails = hasRoom
        opensDetails = false
        opensList = !hasRoom && thread == nil && tab != .inbox
    }

    func dockSidebars() {
        hasFloatingSidebars = false
        listPlace = nil
    }

    /// Whether the window is on its way to another size, for which the system shows and hides
    /// the lists as it likes.
    @ObservationIgnored var isTurning = false
    /// The tab whose list was last put where it belongs. In one that has just come into view, the
    /// system still shows and hides it as it likes.
    @ObservationIgnored var settledTab: AppTab?

    /// The system showed or hid the list of a tab. Only in the one in view can that be what the
    /// person wanted.
    func systemShows(_ isShown: Bool, in tab: AppTab) {
        guard !isTurning, tab == self.tab, tab == settledTab ?? tab, showsList != isShown else { return }
        showsList = isShown
    }

    /// An iPhone Duo was opened, turned or folded.
    func putList(_ place: ListPlace) {
        guard place != listPlace else { return }
        listPlace = place
        // A talk that begins leaves the Inbox's card in view.
        opensList = place == .over && thread == nil && !(hasTalkBelow && tab == .inbox)
    }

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

    /// Notes that what just opened came from its card. Beside the list, it doesn't grow.
    func noteCard(_ id: String) {
        let hasCards = tab == .projects || tab == .work
        card = isStacked && hasCards && path(in: tab).first?.threadID == id ? id : nil
    }

    /// Has a thread beside the Inbox's list, or nothing, whichever tab shows.
    func putBesideInbox(_ thread: ThreadReference?) {
        chosenInInbox = thread
        isInboxInThread = thread != nil
        guard path(in: .inbox) != (thread.map { [$0] } ?? []) else { return }
        trails[.inbox] = nil
        threads[.inbox] = thread
    }

    /// Back to what's chosen in its list, from what that led to.
    func returnToChosen() {
        if isInboxAway { putBesideInbox(chosenInInbox) }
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
        if tab == .inbox { tab = isCoordinator ? .projects : .work }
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
        returnToChosen()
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

    /// Takes a step on the way, once the window shows where it leads.
    func noteStop() {
        let stop = stop
        if stop != nil || !journey.isAway {
            journey.visit(stop, cameByItself: tab == .inbox && !isInboxAway)
        }
    }

    func note(_ threads: Set<String>) {
        var next = journey
        next.note(threads)
        if next != journey { journey = next }
    }

    /// To what the window has shown, in the place it had there.
    func go(to index: Int) {
        guard journey.stops.indices.contains(index) else { return }
        var stop = journey.stops[index]
        // The Inbox has only what waits. What was answered since is in the lists.
        if stop.tab == .inbox, stop != .inbox, chooseInInbox?(stop) != true {
            if stop.thread != nil { stop.tab = lastList ?? .work }
            stop.isCard = false
        }
        journey.go(to: index, as: stop)
        page = nil
        origin = nil
        inboxFirst = nil
        // Another tab takes the thread along that was beside the last one.
        tab = stop.tab
        if let thread = stop.thread, !stop.isCard {
            if threads[stop.tab]?.threadID != thread.threadID || trails[stop.tab] != nil {
                trails[stop.tab] = nil
                threads[stop.tab] = thread
            }
        } else {
            returnToChosen()
        }
        uncoverThread()
    }

    /// The person chose a tab. The one they're in goes back to its list.
    func choose(_ tab: AppTab) {
        origin = nil
        searchedFrom = nil
        if tab == self.tab {
            // Beside its list a thread is in nobody's way.
            if isStacked || tab == .inbox && !answersInThreads { leave() }
            if tab == .inbox { returnToChosen() }
            showsList = true
        } else if coversThread {
            // Its list is what the person goes there for.
            showsList = true
        }
        if tab != .inbox { inboxFirst = nil }
        self.tab = tab
    }

    func search(_ scope: Scope) {
        if let goesElsewhere { return goesElsewhere(.search(scope)) }
        self.scope = scope
        searchedFrom = nil
        // The threads found are in its place, unless they're beside it.
        if isStacked { threads[.search] = nil }
        tab = .search
        showsList = true
    }

    /// There are words to look for now, in a field that's there whatever the tab.
    func beginSearch() {
        guard tab != .search else { return }
        let from = tab
        tab = .search
        searchedFrom = from
        openBeforeSearch = thread
    }

    /// There are none any more: back to where the person was. A thread they found stays.
    func endSearch() {
        guard let from = searchedFrom else { return }
        let found = path(in: .search)
        if from == .inbox, !found.isEmpty, found.last != openBeforeSearch {
            setPath(found, in: .inbox)
            hasFoundInInbox = true
            // It only moved, which is no step to go back.
            if let here = journey.here, here.thread == found.last {
                journey.go(to: journey.index, as: .init(thread: here.thread, tab: .inbox))
            }
        }
        tab = from
    }

    /// To the search field, whatever tab shows.
    func askForSearch() {
        if AppTab.hasFieldApart {
            showsList = true
            wantsSearchField = true
            return
        }
        if isStacked { threads[.search] = nil }
        showsList = true
        tab = .search
        wantsSearchField = true
    }

    /// To one of the four, from the menu bar or the palette.
    func visit(_ tab: AppTab) {
        if tab == .search, !AppTab.hasFieldApart { return askForSearch() }
        showsList = true
        choose(tab)
    }

    func go(on visit: Visit) {
        page = nil
        switch visit {
        case .inbox(let thread, let entry): showInbox(first: thread, entry: entry)
        case .search(let scope): search(scope)
        case .tab(let tab): self.tab = tab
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
        var recent: [ThreadReference]?
    }

    func kept(for server: String) -> String {
        let threads = Dictionary(uniqueKeysWithValues: threads.map { ($0.key.rawValue, $0.value) })
        let data = try? JSONEncoder().encode(
            Kept(server: server, tab: tab, threads: threads, recent: journey.recent))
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
        journey.recall(kept.recent ?? [])
        for (name, thread) in kept.threads { AppTab(rawValue: name).map { threads[$0] = thread } }
    }
}
