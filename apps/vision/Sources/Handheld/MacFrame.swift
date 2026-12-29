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

        var body: some View {
            NavigationSplitView(columnVisibility: visibility) {
                MacSidebar(shell: shell, search: search)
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
                            .safeAreaInset(edge: .bottom, spacing: 0) {
                                if !places.hasInspector(in: .inbox) { StatusLine() }
                            }
                            .navigationTitle(AppTab.inbox.title)
                    } else if let thread = places.path(in: places.tab).first {
                        pane(thread)
                    } else {
                        NoThread().modifier(TalkBelow(shell: shell)).modifier(ClearOfInspector())
                            .navigationTitle(places.tab.title)
                    }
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
            JourneyButtons { false }
            // The system has its own title before all buttons but the sidebar's, and would
            // put these on the other side of the window.
            ToolbarItem(placement: .topBarLeading) {
                WindowTitle(shell: shell).frame(maxWidth: max(200, width - Self.buttons), alignment: .leading)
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
                .environment(\.inspectorRoom, hasInspector ? room : nil)
                .inspector(isPresented: .constant(hasInspector)) {
                    VStack(spacing: 0) {
                        if places.isOnShow(in: tab), let thread = places.thread {
                            RightSidebar(shell: shell, thread: thread)
                        } else {
                            Color.clear
                        }
                        StatusLine()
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

    /// What's open and who's at work, in the corner at the bottom of the right column.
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
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.horizontal, 16)
                .frame(height: 28)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("status-line")
            }
        }
    }

    /// The four places, and below them what the chosen one lists.
    private struct MacSidebar: View {
        @Environment(AppModel.self) private var model
        @Environment(AppPlaces.self) private var places
        let shell: WebShell
        let search: SearchState
        @FocusState private var isSearching: Bool

        var body: some View {
            VStack(spacing: 0) {
                VStack(spacing: 1) {
                    ForEach(AppTab.allCases) { tab in
                        PlaceRow(tab: tab, count: count(of: tab), isChosen: tab == places.tab) {
                            places.choose(tab)
                        }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 8)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("places")
                Divider().padding(.horizontal, 16)
                list.frame(maxHeight: .infinity)
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if let said = Said(model.board) {
                    SaidLabel(said: said).floatingGlass(in: .capsule).padding(8)
                }
            }
            .modifier(SearchField(state: search, placement: .sidebar))
            .searchFocused($isSearching)
            // What's found is listed among all threads.
            .onChange(of: isSearching || !search.text.isEmpty) { _, isOn in
                if isOn, places.tab != .search { places.choose(.search) }
            }
            .onChange(of: places.wantsSearchField, initial: true) { _, isWanted in
                guard isWanted else { return }
                isSearching = true
                places.wantsSearchField = false
            }
        }

        @ViewBuilder
        private var list: some View {
            switch places.tab {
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
                        Text(count, format: .number).monospacedDigit().foregroundStyle(.secondary)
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
