import SwiftUI

/// What's pinned, what's unread and what's at work, as a wall of tiles, and what's snoozed.
struct WorkTab: View {
    let shell: WebShell

    var body: some View {
        TabFrame(shell: shell, tab: .work) { _ in WorkList() }
    }
}

private struct WorkList: View {
    @Environment(AppModel.self) private var model
    @Environment(AppPlaces.self) private var places
    @Environment(\.scenePhase) private var phase
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .subheadline) private var scale = 1.0
    @State private var width = 0.0
    /// Unread threads the person opened. As in Mail, they stay where they were until the
    /// person leaves the list, for it to be the same when they come back from one.
    @State private var opened: Set<String> = []
    /// Where the tiles are while the person looks at them.
    @State private var placed = Placed()
    @State private var showsAllSnoozed = false

    private struct Placed: Equatable {
        var unread: [String] = []
        /// Empty until it's known how much each did.
        var working: [String] = []
        var isCounted = false
        /// How many there were at first, or fewer if some are gone. Later ones get rows of
        /// their own.
        var begun = Begun()

        struct Begun: Equatable {
            var unread = 0
            var working = 0
        }
    }

    var body: some View {
        let board = model.board
        let lists = ThreadLists(
            threads: board.threads, decisions: board.decisions, attention: board.desk.attention,
            opened: opened, at: board.time)
        let shown = arranged(lists, after: placed)
        let unread = lists.unread.arranged(shown.unread)
        let working = lists.working.arranged(shown.working)
        let families = lists.pinned + unread + working
        let room = WallPlan.Room(width: width, scale: scale, isSingle: typeSize.isAccessibilitySize)
        let isLooking = isLooking
        let busy = Busy(
            ids: (lists.pinned + lists.working).filter(\.isWorking).map(\.worker.id), isInSight: isInSight)
        ThreadList(tab: .work, families: families, others: lists.snoozed) {
            // The pins say what these are.
            if !lists.pinned.isEmpty {
                Section { wall(lists.pinned, .pinned, lists.places, room) }.listSectionMargins(.top, 0)
            }
            let news = unread.filter(\.isUnread)
            section(
                Word.unread, unread, .unread, lists.places, room, begun: shown.begun.unread, count: news.count
            ) {
                if !news.isEmpty { ReadUnreadButton(families: news) { opened = [] } }
            }
            section(Word.atWork, working, .working, lists.places, room, begun: shown.begun.working)
            if !lists.snoozed.isEmpty { snoozed(lists.snoozed, room) }
        }
        #if targetEnvironment(macCatalyst)
            .listStyle(.sidebar)
        #else
            .listStyle(.insetGrouped)
        #endif
        .onGeometryChange(for: Double.self) { $0.size.width } action: { width = $0 }
        .overlay {
            if families.isEmpty, lists.snoozed.isEmpty {
                ListStatus {
                    ContentUnavailableView("All quiet", systemImage: AppTab.work.symbol)
                }
            }
        }
        .modifier(
            OnChosen(tab: .work) { id in
                guard let family = families.first(where: { $0.contains(id) }) else { return }
                if family.isUnread { opened.insert(family.speaker.id) }
            })
        .onChange(of: places.tab) { _, tab in
            if tab != .work, places.threads[.work] == nil { opened = [] }
        }
        .onChange(of: phase) { _, phase in
            if phase == .background, places.threads[.work] == nil { opened = [] }
        }
        .onChange(of: busyAgain(in: families)) { _, busy in opened.subtract(busy) }
        .onChange(of: isLooking, initial: true) { placed = isLooking ? shown : Placed() }
        .onChange(of: shown) { if isLooking { placed = shown } }
        .task(id: busy) { if busy.isInSight { await board.news.followSinceRead(of: busy.ids) } }
    }

    /// Whose work to keep up with.
    private struct Busy: Equatable {
        let ids: [String]
        let isInSight: Bool
    }

    /// Whether a thread covers the list.
    private var isCovered: Bool { places.isStacked && places.threads[.work] != nil }
    private var isInSight: Bool { places.tab == .work && phase == .active && !isCovered }
    /// Whether the person sees the list, or will find it as it was. When the app isn't in
    /// front, it may change.
    private var isLooking: Bool { places.tab == .work && (phase == .active || isCovered) }

    /// No tile moves for what's new while the person looks.
    private func arranged(_ lists: ThreadLists, after placed: Placed) -> Placed {
        let news = model.board.news
        let calls = lists.working.reduce(into: [:]) { $0[$1.id] = news.sinceRead[$1.worker.id]?.calls }
        let (unread, working) = (lists.unread.map(\.id), lists.working.map(\.id))
        let before = placed.isCounted ? placed.working : []
        return Placed(
            unread: WallPlan.order(unread, after: placed.unread, calls: [:]),
            working: WallPlan.order(working, after: before, calls: calls),
            isCounted: news.countsSinceRead != nil,
            begun: .init(
                unread: placed.unread.isEmpty ? unread.count : min(placed.begun.unread, unread.count),
                working: before.isEmpty ? working.count : min(placed.begun.working, working.count)))
    }

    /// Those the person gave something to do, while a thread covers the list.
    private func busyAgain(in families: [ThreadFamily]) -> Set<String> {
        guard places.isStacked, places.threads[.work] != nil, !opened.isEmpty else { return [] }
        return opened.intersection(families.filter(\.isWorking).flatMap(\.everyone).map(\.id))
    }

    @ViewBuilder
    private func section(
        _ title: String, _ families: [ThreadFamily], _ kind: WorkWall.Kind, _ places: ThreadLists.Places,
        _ room: WallPlan.Room, begun: Int, count: Int? = nil, @ViewBuilder trailing: () -> some View = { EmptyView() }
    ) -> some View {
        if !families.isEmpty {
            Section {
                wall(families, kind, places, room, begun: begun)
            } header: {
                ListHeading(title: title, count: count ?? families.count, trailing: trailing).modifier(WallHeading())
            }
        }
    }

    private func wall(
        _ families: [ThreadFamily], _ kind: WorkWall.Kind, _ places: ThreadLists.Places, _ room: WallPlan.Room,
        begun: Int = 0
    ) -> some View {
        WorkWall(
            kind: kind, families: families, places: places, opened: opened, begun: begun, room: room, width: width)
    }

    private func snoozed(_ families: [ThreadFamily], _ room: WallPlan.Room) -> some View {
        let few = 2 * room.small
        return Section {
            SnoozedTiles(families: showsAllSnoozed ? families : Array(families.prefix(few)), room: room)
        } header: {
            ListHeading(title: "Snoozed", count: families.count) {
                if families.count > few {
                    Button(showsAllSnoozed ? "Fewer" : "All") {
                        withAnimation(.unlessStill()) { showsAllSnoozed.toggle() }
                    }
                    .buttonStyle(RoomyButtonStyle(height: RowSize.least))
                    .padding(.vertical, -10)
                }
            }
            .modifier(WallHeading())
        }
    }
}

/// Begins where the tiles below it do. Rows have their words further in.
private struct WallHeading: ViewModifier {
    @Environment(\.editMode) private var editMode

    func body(content: Content) -> some View {
        #if targetEnvironment(macCatalyst)
            content
        #else
            if editMode?.wrappedValue.isEditing ?? false {
                content
            } else {
                content.listRowInsets(EdgeInsets(top: 16, leading: 4, bottom: 8, trailing: 4))
            }
        #endif
    }
}

extension [ThreadFamily] {
    fileprivate func arranged(_ ids: [String]) -> [ThreadFamily] {
        let families = Dictionary(map { ($0.id, $0) }) { first, _ in first }
        return ids.compactMap { families[$0] }
    }
}

/// Reads what's unread, as if each had been opened.
private struct ReadUnreadButton: View {
    @Environment(\.threadHand) private var hand
    let families: [ThreadFamily]
    let onRead: () -> Void

    var body: some View {
        Button("Read all") {
            onRead()
            // So many aren't read by a slip of the finger.
            if families.count > 10 {
                hand?.ask(.read(families.flatMap(\.unreadThreads)))
            } else {
                hand?.setRead(true, families)
            }
        }
        .buttonStyle(RoomyButtonStyle(height: RowSize.least))
        .padding(.vertical, -10)
    }
}
