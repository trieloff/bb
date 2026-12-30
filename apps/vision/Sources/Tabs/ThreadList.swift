import SwiftUI

/// A tab's threads as a native list, whatever sections it has: opening one,
/// holding, swiping and selecting several work the same everywhere. On Apple
/// Vision Pro and iPad, a thread opens in a window of its own from its menu.
///
///     ThreadList(tab: .work, families: all) {
///         Section(Word.atWork) { ThreadRows(families: working, style: .working, places: places) }
///     }
struct ThreadList<Content: View>: View {
    @Environment(AppModel.self) private var model
    @Environment(AppPlaces.self) private var places
    @Environment(\.openWindow) private var openWindow
    @Environment(\.threadsAhead) private var ahead
    let tab: AppTab
    /// All it lists, in order, folded away or not.
    let families: [ThreadFamily]
    /// Those it has as cards above the rows.
    let cards: [ThreadFamily]
    /// Reads what it has besides the board's threads.
    let onRefresh: () async -> Void
    /// Threads left it by the person's own doing.
    let onLeave: ([ThreadSummary]) -> Void
    /// Made once: selecting doesn't make all the rows again.
    let content: Content
    @State private var picked: Set<String> = []
    @State private var isPicking = false
    /// When selecting several began with one of them.
    @State private var beganPicking = Date.distantPast
    @State private var prompt: ThreadPrompt?

    init(
        tab: AppTab, families: [ThreadFamily], cards: [ThreadFamily] = [],
        onRefresh: @escaping () async -> Void = {},
        onLeave: @escaping ([ThreadSummary]) -> Void = { _ in }, @ViewBuilder content: () -> Content
    ) {
        self.tab = tab
        self.families = families
        self.cards = cards
        self.onRefresh = onRefresh
        self.onLeave = onLeave
        self.content = content()
    }

    var body: some View {
        ChosenList(
            selection: { selection }, beside: { places.hasFloatingSidebars ? opened : nil },
            content: .init(content: content)
        )
            .contextMenu(forSelectionType: String.self) { menu(for: $0) } primaryAction: { ids in
                // Selecting several, a tap selects.
                if !isPicking, let id = ids.first { open(id) }
            }
            .environment(\.threadHand, hand)
            .environment(\.threadOrder, order)
            .environment(\.threadLinks, links)
            .environment(\.threadsPlace, .list(tab))
            #if os(visionOS)
                .scrollInputBehavior(.enabled, for: .look)
            #endif
            .environment(\.editMode, editMode)
            .refreshedByPulling {
                await model.board.refreshAll()
                await onRefresh()
            }
            .modifier(
                SelectionBars(
                    families: chosen, all: families, isPicking: $isPicking, picked: $picked,
                    hand: hand, pick: pick)
            )
            .modifier(ThreadActionPrompts(prompt: $prompt, onRemoval: leave))
            .accessibilityIdentifier("threads")
            // Those that are gone aren't meant any more.
            .onChange(of: families, initial: true) {
                let (all, board) = (cards + families, model.board)
                ahead?.order(.list(tab)) { ThreadOrder(families: all, open: board.openFamilies).ids }
                guard !picked.isEmpty else { return }
                picked = picked.filter { id in families.contains { $0.contains(id) } }
            }
            .task(id: (cards + families).map(\.id)) {
                await model.board.news.readLevels(of: (cards + families).flatMap(\.ids))
            }
    }

    private var order: ThreadOrder {
        ThreadOrder(families: cards + families, open: model.board.openFamilies)
    }

    private var links: ThreadLinks {
        ThreadLinks(
            open: { thread in reference(to: thread).map { places.open($0) } },
            openInWindow: openInWindow, link: link(to:))
    }

    private var hand: ThreadHand {
        ThreadHand(board: model.board, prompt: $prompt, onRemoval: leave)
    }

    // MARK: - Selecting

    /// The ones selected, without those whose family is.
    private var chosen: [ThreadFamily] {
        picked.isEmpty ? [] : families.flatMap { $0.chosen(from: picked) }
    }

    /// The one of its threads that's open.
    private var opened: String? { places.path(in: tab).first?.threadID }

    /// With the thread after the list, nothing is selected in it, so tapping the
    /// one left a moment ago goes back to it. Below floating sidebars, the row says
    /// it itself, more quietly than the system. Beside the list, the one chosen there
    /// stays selected along the links that lead on from it: the system takes
    /// another selection for a reason to begin anew.
    private var selection: Binding<Set<String>> {
        Binding {
            if isPicking { return picked }
            let saysItself = places.isStacked || places.hasFloatingSidebars
            return saysItself ? [] : Set([opened].compactMap(\.self))
        } set: { ids in
            if isPicking {
                // As the list begins, it lets go of the thread that's open, and
                // would take the first one selected along with it.
                if ids.isEmpty, beganPicking.timeIntervalSinceNow > -0.5 { return }
                picked = ids
            } else if ids.count > 1 {
                // With the shift key or two fingers, as the system does it.
                picked = ids
                isPicking = true
            } else if let id = ids.first {
                open(id)
            }
        }
    }

    /// Begins selecting several, with these.
    private func pick(_ ids: Set<String>) {
        beganPicking = .now
        withAnimation(.unlessStill()) {
            isPicking = true
            picked = ids
        }
    }

    private var editMode: Binding<EditMode> {
        Binding { isPicking ? .active : .inactive } set: { mode in
            isPicking = mode.isEditing
            if !isPicking { picked = [] }
        }
    }

    private func open(_ id: String) {
        guard places.threads[tab]?.threadID != id || places.isStacked,
            let thread = family(id)?.thread, let reference = reference(to: thread)
        else { return }
        places.open(reference)
    }

    // MARK: - The menu

    @ViewBuilder
    private func menu(for ids: Set<String>) -> some View {
        if ids.count > 1 {
            SelectionMenu(families: families.flatMap { $0.chosen(from: ids) }, hand: hand)
        } else if let id = ids.first, let family = family(id) {
            ThreadMenu(
                family: family, hand: hand, link: link(to: family.thread),
                openInWindow: { openInWindow(family.thread) },
                select: { pick([id]) },
                next: { order.next(after: id) })
        }
    }

    private func family(_ id: String) -> ThreadFamily? {
        for family in cards + families { if let found = family.family(of: id) { return found } }
        return nil
    }

    private func openInWindow(_ thread: ThreadSummary) {
        guard let reference = reference(to: thread) else { return }
        openWindow(id: WindowID.thread, value: reference)
    }

    private func reference(to thread: ThreadSummary) -> ThreadReference? {
        model.activeProfileID.map {
            ThreadReference(profileID: $0, threadID: thread.id, projectID: thread.projectID)
        }
    }

    private func link(to thread: ThreadSummary) -> URL? {
        guard let server = model.activeProfile?.serverURL, let path = reference(to: thread)?.path
        else { return nil }
        return ServerAddress.pageURL(server: server, path: path)
    }

    /// The page doesn't stay on a thread archived or deleted from the list. With
    /// the plugin it goes on to the next one, to get through them all.
    private func leave(_ threads: [ThreadSummary], for next: String?) {
        withAnimation(.unlessStill()) {
            isPicking = false
            picked = []
        }
        onLeave(threads)
        guard let current = places.threads[tab]?.threadID, threads.contains(where: { $0.id == current })
        else { return }
        if let next, model.board.decisions != nil { open(next) } else { places.leave() }
    }
}

/// Asks itself what's chosen. If the list around it did, all its rows would be made anew with
/// each press, as what they can do with threads is handed to them there.
private struct ChosenList<Content: View>: View {
    let selection: () -> Binding<Set<String>>
    let beside: () -> String?
    let content: Same<Content>

    var body: some View {
        List(selection: selection()) { content }.environment(\.threadBeside, beside())
    }
}

/// The same rows for as long as nobody hands over others.
private struct Same<Content: View>: View, Equatable {
    let id = UUID()
    let content: Content

    nonisolated static func == (one: Self, other: Self) -> Bool { one.id == other.id }

    var body: some View { content }
}

/// Does something with the thread that opens in a tab. A list that read this itself would make
/// all its rows anew with each press, while the person waits for the thread.
struct OnChosen: ViewModifier {
    @Environment(AppPlaces.self) private var places
    let tab: AppTab
    let action: (String) -> Void

    func body(content: Content) -> some View {
        content.onChange(of: places.threads[tab]?.threadID, initial: true) { _, id in
            if let id { action(id) }
        }
    }
}

/// The rows of some families in a `ThreadList`, with the threads of the open ones
/// below them.
struct ThreadRows: View {
    @Environment(AppModel.self) private var model
    @Environment(\.threadHand) private var hand
    @Environment(\.threadOrder) private var order
    let families: [ThreadFamily]
    var style = ThreadRow.Style.plain
    let places: ThreadLists.Places
    /// The names with what was searched for in them, by thread.
    var titles: [String: AttributedString] = [:]
    /// The coordinators' water, where they show what their projects are at.
    var water: WaterPictures?
    /// Whether each has its picture.
    var haveTiles = false
    /// Whether the families show their threads, whatever the person folded.
    var opensAll = false

    var body: some View {
        let board = model.board
        let rows = ThreadListRow.rows(of: families) {
            opensAll || board.openFamilies.contains($0.id)
        }
        // The list would crash on news that its rows' closure hears of before the rows do.
        let coordinators = water == nil ? [:] : board.decisions?.coordinators ?? [:]
        ForEach(rows) { row in
            Group {
                if let water, let coordinator = coordinators[row.id] {
                    CoordinatorRow(
                        row: row, coordinator: coordinator, water: { water.rows[row.id] },
                        sign: places.signs[row.id], isLast: row.id == rows.last?.id,
                        onFold: { fold(row) })
                } else {
                    ThreadRow(
                        row: row, style: style,
                        // Under its family that goes without saying.
                        place: row.depth == 0 ? places.names[row.id] : nil,
                        sign: places.signs[row.id], title: titles[row.id], hasTile: haveTiles,
                        onFold: { fold(row) })
                }
            }
            .tag(row.id)
            .modifier(RowPlace(id: row.id))
            .modifier(PinDraggable(id: water == nil || row.depth > 0 ? nil : row.id))
            .modifier(
                ThreadSwipeActions(family: row.family, hand: hand) { order.next(after: row.id) })
        }
    }

    private func fold(_ row: ThreadListRow) {
        guard !opensAll else { return }
        withAnimation(.unlessStill()) { model.board.setFamily(row.id, isOpen: !row.isOpen) }
    }
}

/// The threads of a list as they follow each other.
struct ThreadOrder: Equatable {
    var families: [ThreadFamily] = []
    var open: Set<String> = []

    /// All that have a row.
    var ids: [String] { ThreadListRow.rows(of: families) { open.contains($0.id) }.map(\.id) }

    /// The thread to go on with when this one leaves with its family.
    func next(after id: String) -> String? {
        let rows = ThreadListRow.rows(of: families) { open.contains($0.id) }
        return rows.first { $0.id == id }.flatMap { ThreadListRow.next(after: $0, in: rows) }
    }
}

/// Where a thread opens, for what isn't a row of the list.
@MainActor
struct ThreadLinks {
    let open: (ThreadSummary) -> Void
    let openInWindow: (ThreadSummary) -> Void
    let link: (ThreadSummary) -> URL?
}

extension EnvironmentValues {
    @Entry var threadLinks: ThreadLinks?
    /// What the list around a row does with threads.
    @Entry var threadHand: ThreadHand?
    @Entry var threadOrder = ThreadOrder()
}

extension ThreadFamily {
    var ids: [String] { [id] + members.flatMap(\.ids) }

    /// The ones selected, each with its members: those go along anyway.
    func chosen(from ids: Set<String>) -> [ThreadFamily] {
        ids.contains(id) ? [self] : members.flatMap { $0.chosen(from: ids) }
    }
}

extension EnvironmentValues {
    /// The thread that's open beside a list which doesn't leave it to the system to
    /// mark its row.
    @Entry var threadBeside: String?
}

/// A thread's place in a list, marked while it's the one that's open.
struct RowPlace: ViewModifier {
    @Environment(\.threadBeside) private var threadBeside
    let id: String
    /// Whether the rows have no cards below them.
    var isOnGround = false

    func body(content: Content) -> some View {
        let isOpen = threadBeside == id
        content
            .accessibilityAddTraits(isOpen ? .isSelected : [])
            .readiesThread(id)
            .listRowInsets(.vertical, 9)
            .listRowBackground(hasOwnGround || isOpen ? ground(isOpen) : nil)
    }

    private var hasOwnGround: Bool {
        #if os(visionOS) || targetEnvironment(macCatalyst)
            // The window's glass, which the system lights up below the one that's open.
            false
        #else
            isOnGround
        #endif
    }

    private func ground(_ isOpen: Bool) -> some View {
        Rectangle().fill(Shade.hollow).opacity(isOpen ? 1 : 0)
            .background(isOnGround ? AnyShapeStyle(.clear) : AnyShapeStyle(Shade.paper))
    }
}
