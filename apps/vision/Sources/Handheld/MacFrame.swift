#if targetEnvironment(macCatalyst)
    import SwiftUI

    /// The main window of a Mac, of the system's own parts: the places and their list in a
    /// sidebar, the thread or the card in front of the Inbox, and what there is to know
    /// about the thread in an inspector that's always there.
    struct MacFrame: View {
        @Environment(AppPlaces.self) private var places
        let shell: WebShell
        let search: SearchState
        @State private var width = 0.0
        /// Whether the bar is the window's own, and not in the thread's column below that.
        @State private var hasBarInTitle = true

        var body: some View {
            NavigationSplitView(columnVisibility: visibility) {
                MacSidebar(shell: shell, search: search)
                    .toolbar(removing: .sidebarToggle)
                    .navigationSplitViewColumnWidth(min: 220, ideal: 270, max: 380)
            } detail: {
                stack
            }
            .modifier(MacInspector(shell: shell, tab: places.tab))
            .onGeometryChange(for: Double.self) { $0.size.width } action: { width = $0 }
            .onGeometryChange(for: Bool.self) { $0.size.width >= Self.roomy } action: { isRoomy in
                places.showsList = isRoomy
            }
        }

        /// How wide a window has to be for the thread to have room beside both sidebars.
        /// Below that the list would lie over it.
        private static let roomy = 1000.0
        /// What the toolbar has besides the title.
        private static let buttons = 600.0
        /// The title of a window is no higher.
        private static let titleHeight = 60.0

        private var visibility: Binding<NavigationSplitViewVisibility> {
            Binding {
                places.showsList ? .all : .detailOnly
            } set: {
                places.showsList = $0 != .detailOnly
            }
        }

        private var stack: some View {
            let front = places.tab == .inbox ? InboxFront(shell: shell, places: places) : nil
            return NavigationStack(path: path(after: front == nil ? 1 : 0)) {
                Group {
                    if let front {
                        front.modifier(TalkBelow(shell: shell))
                            .navigationTitle(AppTab.inbox.title)
                    } else if let thread = places.path(in: places.tab).first {
                        pane(thread)
                    } else {
                        NoThread().modifier(TalkBelow(shell: shell)).modifier(ClearOfInspector())
                            .navigationTitle(places.tab.title)
                    }
                }
                .onGeometryChange(for: Bool.self) { $0.safeAreaInsets.top < Self.titleHeight } action: {
                    hasBarInTitle = $0
                }
                .showsOnlyBarButtons()
                .toolbar { controls }
                .toolbar(removing: .title)
                .navigationDestination(for: ThreadReference.self) { thread in
                    pane(thread).showsOnlyBarButtons().toolbar { controls }.toolbar(removing: .title)
                        .navigationBarBackButtonHidden()
                }
            }
        }

        private func pane(_ thread: ThreadReference) -> some View {
            ThreadPane(shell: shell, tab: places.tab, thread: thread)
        }

        @ToolbarContentBuilder
        private var controls: some ToolbarContent {
            // The system's own is disabled at times, once a thread was open.
            ToolbarItem(placement: .topBarLeading) {
                Button("Sidebar", systemImage: "sidebar.leading") { places.showsList.toggle() }
                    .help(places.showsList ? "Hide Sidebar" : "Show Sidebar")
                    .accessibilityIdentifier("toggle-sidebar")
            }
            JourneyButtons { false }
            // The system has its own title before all buttons but the sidebar's, and would
            // put these on the other side of the window.
            ToolbarItem(placement: .topBarLeading) {
                // Where there's too little room for all, the system leaves out the sidebar's button.
                WindowTitle(shell: shell)
                    .frame(maxWidth: hasBarInTitle ? max(200, width - Self.buttons) : 80, alignment: .leading)
            }
            .sharedBackgroundVisibility(.hidden)
            ToolbarItem(placement: .topBarTrailing) { SettingsMenu(shell: shell) }
            PluginToolbarItems(shell: shell, placement: .topBarTrailing)
            ToolbarItem(placement: .topBarTrailing) { NewThreadButton(shell: shell) }
        }

        /// The part of the way that isn't the first screen's.
        private func path(after count: Int) -> Binding<[ThreadReference]> {
            let tab = places.tab
            return Binding {
                Array(places.path(in: tab).dropFirst(count))
            } set: { next in
                places.setPath(places.path(in: tab).prefix(count) + next, in: tab)
            }
        }
    }

    /// A window with one thread. Only in a split view does the system put the title and the
    /// buttons of a navigation stack into the window's own toolbar.
    struct MacThreadFrame<Content: View>: View {
        @ViewBuilder let content: Content

        var body: some View {
            NavigationSplitView(columnVisibility: .constant(.detailOnly)) {
                Color.clear.toolbar(removing: .sidebarToggle)
            } detail: {
                content
            }
        }
    }

    /// What there is to know about the thread in front, always beside it.
    struct MacInspector: ViewModifier {
        @Environment(AppPlaces.self) private var places
        let shell: WebShell
        let tab: AppTab
        @State private var room = InspectorRoom()

        func body(content: Content) -> some View {
            let hasInspector = places.hasInspector(in: tab)
            content
                .background { FillsWindow() }
                .environment(\.inspectorRoom, hasInspector ? room : nil)
                .inspector(isPresented: .constant(hasInspector)) {
                    Group {
                        if places.isOnShow(in: tab), let thread = places.thread {
                            RightSidebar(shell: shell, thread: thread)
                        } else {
                            Color.clear
                        }
                    }
                    .onGeometryChange(for: Double.self) { $0.size.width } action: { room.inspector = $0 }
                    // What's opened in it may need more room than the details do.
                    .inspectorColumnWidth(min: 270, ideal: 300, max: 900)
                }
                .onGeometryChange(for: Double.self) { $0.size.width } action: { room.window = $0 }
                .onAppear {
                    places.dockSidebars()
                    places.hasRoomForDetails = true
                }
                .modifier(TakesPanel(shell: shell, isOnShow: places.isOnShow(in: tab)))
        }
    }

    extension AppPlaces {
        /// A card has the room to itself.
        fileprivate func hasInspector(in tab: AppTab) -> Bool { tab != .inbox || thread != nil }
    }

    /// What's open and who's at work, at the bottom of the sidebar.
    private struct StatusLine: View {
        @Environment(AppModel.self) private var model

        var body: some View {
            let board = model.board
            if board.hasLoaded {
                let status = StatusCounts(
                    attention: board.desk.attention, decisions: board.decisions, threads: board.threads)
                HStack(spacing: 14) {
                    ForEach(status.counts) { CountLabel(count: $0).help($0.spoken) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 18)
                .frame(height: 28)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("status-line")
            }
        }
    }

    /// The four places, below them what the chosen one lists, and last what's open in all.
    private struct MacSidebar: View {
        @Environment(AppModel.self) private var model
        @Environment(AppPlaces.self) private var places
        let shell: WebShell
        let search: SearchState
        @FocusState private var isSearching: Bool
        /// What one may look for is there from when the person goes into the empty field until
        /// there are words, or they leave it.
        @State private var suggests = false
        /// As they were then.
        @State private var rising: [Topic] = []
        private let recents = RecentSearches.shared

        var body: some View {
            VStack(spacing: 0) {
                VStack(spacing: 1) {
                    ForEach(AppTab.allCases) { tab in
                        PlaceRow(tab: tab, count: count(of: tab), isChosen: tab == places.tab) {
                            places.choose(tab)
                            search.clear()
                            leaveField()
                        }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 8)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("places")
                Divider().padding(.horizontal, 16)
                lists.frame(maxHeight: .infinity)
                    .safeAreaInset(edge: .bottom, spacing: 0) {
                        if let said = Said(model.board) {
                            SaidLabel(said: said).floatingGlass(in: .capsule).padding(8)
                        }
                    }
                StatusLine()
            }
            .modifier(SearchField(state: search, placement: .sidebar))
            .searchFocused($isSearching)
            .environment(\.searchMark, search.mark)
            .background {
                let picks = picks
                SearchKeys(isOn: !picks.isEmpty, hasMark: search.mark != nil, onStep: step, onOpen: openMarked)
                    .accessibilityHidden(true)
                    .onChange(of: picks) { search.mark = nil }
            }
            // What's found is listed among all threads.
            .onChange(of: search.isOn) { _, isOn in
                suggests = false
                if isOn { places.beginSearch() } else { places.endSearch() }
            }
            .onChange(of: isSearching) { _, isSearching in
                suggests = isSearching && !search.isOn
                if suggests { rising = Array(model.board.topics.rising.prefix(ThreadTopics.most)) }
            }
            .onChange(of: places.showsList) { _, isShown in if !isShown { leaveField() } }
            // Gone elsewhere by a link, a key or back.
            .onChange(of: places.tab) { _, tab in if tab != .search { search.clear() } }
            .onChange(of: places.wantsSearchField, initial: true) { _, isWanted in
                guard isWanted else { return }
                isSearching = true
                places.wantsSearchField = false
            }
        }

        /// What the arrow keys go through, in its order on the screen.
        private var picks: [SearchPick] {
            showsStart ? rising.map { .topic($0.id) } + recents.searches.map { .recent($0) } : []
        }

        private func step(_ steps: Int) {
            search.mark = SearchPick.step(steps, from: search.mark, in: picks)
            // The keyboard stays in the field, so nobody would say it.
            let words: String? =
                switch search.mark {
                case .topic(let id): rising.first { $0.id == id }?.name
                case .recent(let words): words
                case nil: nil
                }
            if let words { AccessibilityNotification.Announcement(words).post() }
        }

        private func openMarked() {
            switch search.mark {
            case .topic(let id): rising.first { $0.id == id }.map(search.choose)
            case .recent(let words): search.text = words
            case nil: return
            }
            search.finish()
            leaveField()
        }

        private func leaveField() {
            suggests = false
            isSearching = false
        }

        private var showsStart: Bool { suggests && !(rising.isEmpty && recents.searches.isEmpty) }

        /// The one before the search stays below what's found, and where it was scrolled to.
        private var lists: some View {
            ZStack {
                ForEach(AppTab.allCases.filter { $0 == places.tab || $0 == places.searchedFrom }) { tab in
                    let isInFront = tab == places.tab && !showsStart
                    list(of: tab)
                        .opacity(isInFront ? 1 : 0)
                        .allowsHitTesting(isInFront)
                        .accessibilityHidden(!isInFront)
                }
                if showsStart {
                    SearchStart(state: search, rising: rising, recents: recents) {
                        search.finish()
                        leaveField()
                    }
                }
            }
        }

        @ViewBuilder
        private func list(of tab: AppTab) -> some View {
            switch tab {
            case .inbox: InboxTab(shell: shell)
            case .work: WorkTab(shell: shell)
            case .projects: ProjectsTab(shell: shell)
            case .search: SearchTab(shell: shell, state: search)
            }
        }

        private func count(of tab: AppTab) -> Int {
            switch tab {
            case .inbox: model.board.desk.attention?.stops.count ?? 0
            case .projects: model.board.unreadCoordinators
            case .work, .search: 0
            }
        }
    }

    private struct PlaceRow: View {
        let tab: AppTab
        let count: Int
        let isChosen: Bool
        let choose: () -> Void

        var body: some View {
            Button(action: choose) {
                HStack(spacing: 7) {
                    Image(systemName: tab.symbol).foregroundStyle(.tint).frame(width: 20)
                        .accessibilityHidden(true)
                    Text(tab.title)
                    Spacer(minLength: 0)
                    if count > 0 {
                        Text(count, format: .number).monospacedDigit().foregroundStyle(Shade.softWords)
                    }
                }
                .padding(.horizontal, 8)
                .frame(height: 28)
                .background(
                    isChosen ? AnyShapeStyle(.quaternary) : AnyShapeStyle(.clear),
                    in: .rect(cornerRadius: 8))
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(isChosen ? .isSelected : [])
            .accessibilityIdentifier("place-\(tab.rawValue)")
        }
    }
#endif
