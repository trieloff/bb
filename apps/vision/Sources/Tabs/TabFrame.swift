import SwiftUI

/// A tab's list and the thread opened from it: one after the other where there's
/// room for one, side by side otherwise. An iPhone Duo is both, and keeps its
/// place as it opens and closes.
struct TabFrame<Items: View, Front: View>: View {
    @Environment(AppPlaces.self) private var places
    let shell: WebShell
    let tab: AppTab
    /// What's beside the list while no thread is open, if there is something.
    let front: Front?
    /// What the system shows of the columns. Each tab has some of its own.
    @State private var visibility = NavigationSplitViewVisibility.all
    /// The tab's list. It's told whether it's on the flat half of a folded
    /// iPhone Duo, where there's only room for the rows.
    @ViewBuilder let items: (_ isDesk: Bool) -> Items
    #if os(iOS)
        @State private var fold: Fold?
        /// Whether the list was open while the device was flat.
        @State private var flatList: Bool?
    #endif

    var body: some View {
        if places.isStacked { stack } else { columns }
    }

    private var stack: some View {
        NavigationStack(path: path(after: 0)) {
            items(false)
                .modifier(ListBar(shell: shell, tab: tab))
                .modifier(ListControls(shell: shell, tab: tab))
                .navigationDestination(for: ThreadReference.self, destination: pane)
        }
        .modifier(DetailsPlace(shell: shell, tab: tab))
    }

    private func pane(_ thread: ThreadReference) -> some View {
        ThreadPane(shell: shell, tab: tab, thread: thread)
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
        NavigationSplitView(columnVisibility: $visibility) {
            items(false)
                .modifier(ListBar(shell: shell, tab: tab))
                #if os(visionOS)
                    .navigationSplitViewColumnWidth(min: 320, ideal: 360, max: 460)
                #else
                    .toolbar(removing: isDesk || places.hasTabsInList ? .sidebarToggle : nil)
                    .background { if places.hasTabsInList { SidebarToggleRemover() } }
                #endif
        } detail: {
            NavigationStack(path: path(after: front == nil ? 1 : 0)) {
                detail.navigationDestination(for: ThreadReference.self, destination: page)
            }
        }
        .navigationSplitViewStyle(.balanced)
        .onChange(of: places.showsList, initial: true) { visibility = wanted }
        .onChange(of: visibility) { follow(visibility) }
        #if os(iOS)
            .toolbarVisibility(places.hasTabsInList ? .hidden : .automatic, for: .tabBar)
            // Up behind a tab bar at the top, or that's white over the list.
            .ignoresSafeArea(.container, edges: .top)
            .onFoldChange { next in withAnimation { fold = next } }
            .onChange(of: fold?.direction) { before, pose in arrange(for: pose, after: before) }
            // The system shows the column whenever an iPhone Duo opens, so it
            // takes more than hiding it once.
            .onChange(of: isDesk && places.showsList) { _, isInTheWay in
                if isInTheWay { Task { withAnimation { places.showsList = false } } }
            }
        #endif
    }

    @ViewBuilder
    private var detail: some View {
        if let front {
            onDesk(yieldsToKeyboard: true) { front }.modifier(ListControls(shell: shell, tab: tab))
        } else if let thread = places.path(in: tab).first {
            page(thread)
        } else {
            onDesk {
                ContentUnavailableView("No thread open", systemImage: "bubble.left.and.text.bubble.right")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .modifier(ListControls(shell: shell, tab: tab))
        }
    }

    private func page(_ thread: ThreadReference) -> some View {
        ThreadPane(shell: shell, tab: tab, thread: thread) { page in onDesk { page } }
            .modifier(ListControls(shell: shell, tab: tab))
            .modifier(DetailsPlace(shell: shell, tab: tab, thread: thread))
    }

    #if os(visionOS)
        private func onDesk(
            yieldsToKeyboard: Bool = false, @ViewBuilder _ page: () -> some View
        ) -> some View { page() }
    #else
        private func onDesk(
            yieldsToKeyboard: Bool = false, @ViewBuilder _ page: () -> some View
        ) -> some View {
            DeskLayout(
                backdrop: ShellSurface.backdrop(of: shell), yieldsToKeyboard: yieldsToKeyboard,
                page: page
            ) { items(true) }
        }

        /// Standing like a laptop, the list has the flat half and needs no
        /// column.
        private var isDesk: Bool { fold?.direction == .across }

        /// A fold down the middle suits a list on one side and the thread on the
        /// other.
        private func arrange(for pose: Fold.Direction?, after before: Fold.Direction?) {
            withAnimation {
                if before == nil { flatList = places.showsList }
                switch pose {
                case .upright: places.showsList = true
                case .across: places.showsList = false
                case nil: places.showsList = flatList ?? places.showsList
                }
            }
        }
    #endif

    private var wanted: NavigationSplitViewVisibility { places.showsList ? .all : .detailOnly }

    /// Takes note that a swipe showed or hid the list. A tab that comes back only
    /// tells how it was when it was left.
    private func follow(_ next: NavigationSplitViewVisibility) {
        guard (next != .detailOnly) != places.showsList else { return }
        if places.tab == tab, .now - places.tabSince > .milliseconds(700) {
            places.showsList = next != .detailOnly
        } else {
            visibility = wanted
        }
    }
}

extension TabFrame where Front == EmptyView {
    init(shell: WebShell, tab: AppTab, @ViewBuilder items: @escaping (_ isDesk: Bool) -> Items) {
        self.init(shell: shell, tab: tab, front: nil, items: items)
    }
}

#if os(iOS)
    /// SwiftUI now and then forgets to tell the system's split view that its button
    /// goes. The button would then take the place of the tabs.
    private struct SidebarToggleRemover: UIViewControllerRepresentable {
        func makeUIViewController(context: Context) -> UIViewController { Remover() }

        func updateUIViewController(_ remover: UIViewController, context: Context) {}

        private final class Remover: UIViewController {
            override func viewIsAppearing(_ animated: Bool) {
                super.viewIsAppearing(animated)
                remove()
            }

            override func viewDidAppear(_ animated: Bool) {
                super.viewDidAppear(animated)
                remove()
            }

            private func remove() {
                guard let split = splitViewController else { return }
                if split.displayModeButtonVisibility != .never { split.displayModeButtonVisibility = .never }
            }
        }
    }
#endif
