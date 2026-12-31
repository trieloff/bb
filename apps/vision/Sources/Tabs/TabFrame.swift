import SwiftUI

/// A tab's list and the thread opened from it: one after the other where there's
/// room for one, side by side otherwise. An iPhone Duo is both, and keeps its
/// place as it opens and closes.
struct TabFrame<Items: View, Front: View>: View {
    @Environment(AppPlaces.self) private var places
    @Namespace private var cardSpace
    let shell: WebShell
    let tab: AppTab
    #if os(visionOS)
        @State private var listWidth = 0.0
    #endif
    /// What's beside the list while no thread is open, if there is something.
    let front: Front?
    /// The tab's list. It's told whether it's on the flat half of a folded
    /// iPhone Duo, where there's only room for the rows.
    @ViewBuilder let items: (_ isDesk: Bool) -> Items
    #if os(iOS)
        @State private var fold: Fold?
        /// Whether the list was open while the device was flat.
        @State private var flatList: Bool?
        /// What the list takes of the page's room. The system says so only once it's there.
        @State private var listWidth = 320.0
    #endif

    var body: some View {
        #if targetEnvironment(macCatalyst)
            // `MacFrame` has the rest.
            items(false)
        #else
            frame
        #endif
    }

    @ViewBuilder
    private var frame: some View {
        if places.isStacked {
            stack
        } else if places.hasFloatingSidebars {
            // `FloatingFrame` has the rest.
            NavigationStack {
                list.toolbar {
                    ToolbarItem(placement: .topBarTrailing) { SettingsMenu(shell: shell) }
                    ToolbarItem(placement: .topBarTrailing) { NewButton(shell: shell, tab: tab) }
                }
                #if os(iOS)
                    .background { TabsCurtain(isClosed: !places.showsList) }
                #endif
            }
        } else {
            columns
        }
    }

    private var list: some View { items(false).modifier(ListBar(shell: shell, tab: tab)) }

    private var stack: some View {
        NavigationStack(path: path(after: 0)) {
            list
                #if os(iOS)
                    .modifier(KeepsEnd(isCovered: !places.path(in: tab).isEmpty))
                #endif
                .modifier(ListControls(shell: shell, tab: tab))
                .navigationDestination(for: ThreadReference.self, destination: pane)
        }
        .environment(\.cardSpace, cardSpace)
        .modifier(DetailsPlace(shell: shell, tab: tab))
    }

    private func pane(_ thread: ThreadReference) -> some View {
        ThreadPane(shell: shell, tab: tab, thread: thread)
            .grownFromCard((tab == .projects || tab == .work) && places.card == thread.threadID, thread, in: cardSpace)
    }

    /// The part of the way that isn't the pane's own content.
    private func path(after count: Int) -> Binding<[ThreadReference]> {
        Binding {
            Array(places.path(in: tab).dropFirst(count))
        } set: { next in
            places.setPath(places.path(in: tab).prefix(count) + next, in: tab)
        }
    }

    // MARK: - Side by side

    private var columns: some View {
        NavigationSplitView(columnVisibility: visibility) {
            #if os(visionOS)
                list.navigationSplitViewColumnWidth(min: 390, ideal: 400, max: 480)
                    .onGeometryChange(for: Double.self) { $0.size.width } action: { listWidth = $0 }
            #else
                list.toolbar(removing: isDesk ? .sidebarToggle : nil)
            #endif
        } detail: {
            NavigationStack(path: path(after: front == nil ? 1 : 0)) {
                detail.navigationDestination(for: ThreadReference.self, destination: page)
            }
        }
        .navigationSplitViewStyle(.balanced)
        #if os(iOS)
            .background {
                LaysList(places: places, tab: tab, isOver: places.listPlace == .over, isShown: places.showsList)
            }
            // Up behind a tab bar at the top, or that's white over the list.
            .ignoresSafeArea(.container, edges: .top)
            .onFoldChange { next in withAnimation(.unlessStill(.large)) { fold = next } }
            .onChange(of: places.pose, initial: true) { before, pose in arrange(for: pose, after: before) }
            // The system shows the column whenever an iPhone Duo opens, so it
            // takes more than hiding it once.
            .onChange(of: isDesk && places.showsList) { _, isInTheWay in
                if isInTheWay { Task { withAnimation(.unlessStill(.large)) { places.showsList = false } } }
            }
            // The keyboard would lie over it.
            .onChange(of: places.coversThread && places.showsList) { _, isOver in
                if isOver, places.tab == tab { UIApplication.stopWriting() }
            }
            .modifier(DetailsPlace(shell: shell, tab: tab))
        #else
            .modifier(
                DetailsPlace(shell: shell, tab: tab, listWidth: places.showsList ? listWidth : 0))
        #endif
    }

    @ViewBuilder
    private var detail: some View {
        if let front {
            onDesk { front }
                .modifier(ListControls(shell: shell, tab: tab))
        } else {
            FirstThread(tab: tab) { thread in
                if let thread { page(thread) } else { nothing }
            }
        }
    }

    private var nothing: some View {
        onDesk { NoThread() }.modifier(ListControls(shell: shell, tab: tab))
    }

    private func page(_ thread: ThreadReference) -> some View {
        ThreadPane(shell: shell, tab: tab, thread: thread) { page in onDesk { page } }
            .modifier(ListControls(shell: shell, tab: tab))
    }

    #if os(visionOS)
        private func onDesk(@ViewBuilder _ page: () -> some View) -> some View { page() }
    #else
        private func onDesk(@ViewBuilder _ page: () -> some View) -> some View {
            DeskLayout(page: page) { items(true) }
                .modifier(
                    KeepsWidth(
                        isBeside: places.listPlace == .beside, isShown: places.showsList, list: $listWidth))
        }

        /// Standing like a laptop, the list has the flat half and needs no
        /// column, unless a talk is there.
        private var isDesk: Bool { fold?.direction == .across && !places.hasTalkBelow }

        /// A fold down the middle suits a list on one side and the thread on the
        /// other.
        private func arrange(for pose: Fold.Direction?, after before: Fold.Direction?) {
            withAnimation(.unlessStill(.large)) {
                if before == nil { flatList = places.keepsList }
                switch pose {
                case .upright: places.keepsList = true
                case .across: places.keepsList = false
                case nil: places.keepsList = flatList ?? places.keepsList
                }
            }
        }
    #endif

    private var visibility: Binding<NavigationSplitViewVisibility> {
        Binding {
            places.showsList ? .all : .detailOnly
        } set: {
            #if os(iOS)
                places.systemShows($0 != .detailOnly, in: tab)
            #else
                places.showsList = $0 != .detailOnly
            #endif
        }
    }
}

/// The thread opened from a tab's list. It's looked up in a view of its own, along
/// with who has the page: the column's stack may come later, and while somebody
/// writes, not at all.
private struct FirstThread<Content: View>: View {
    @Environment(AppPlaces.self) private var places
    let tab: AppTab
    @ViewBuilder let content: (ThreadReference?) -> Content

    var body: some View { content(places.path(in: tab).first) }
}

struct NoThread: View {
    var body: some View {
        ContentUnavailableView("No thread open", systemImage: "bubble.left.and.bubble.right")
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background { Ground() }
    }
}

extension TabFrame where Front == EmptyView {
    init(shell: WebShell, tab: AppTab, @ViewBuilder items: @escaping (_ isDesk: Bool) -> Items) {
        self.init(shell: shell, tab: tab, front: nil, items: items)
    }
}
