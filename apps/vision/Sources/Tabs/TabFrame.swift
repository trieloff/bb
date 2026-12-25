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
    /// Whether it's the one frame around all tabs of an iPad, which then only have
    /// their lists for it.
    var holdsTabs = false
    /// The tab's list. It's told whether it's on the flat half of a folded
    /// iPhone Duo, where there's only room for the rows.
    @ViewBuilder let items: (_ isDesk: Bool) -> Items
    #if os(iOS)
        @State private var fold: Fold?
        /// Whether the list was open while the device was flat.
        @State private var flatList: Bool?
    #endif

    var body: some View {
        if places.isStacked {
            stack
        } else if places.hasTabsInList, !holdsTabs {
            // The frame around it has the rest.
            list
        } else {
            columns
        }
    }

    private var list: some View { items(false).modifier(ListBar(shell: shell, tab: tab)) }

    private var stack: some View {
        NavigationStack(path: path(after: 0)) {
            list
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
        NavigationSplitView(columnVisibility: visibility) {
            #if os(visionOS)
                list.navigationSplitViewColumnWidth(min: 320, ideal: 360, max: 460)
            #else
                if holdsTabs {
                    items(false)
                        .toolbar(removing: .sidebarToggle)
                        .background { SidebarToggleRemover() }
                } else {
                    list.toolbar(removing: isDesk ? .sidebarToggle : nil)
                }
            #endif
        } detail: {
            NavigationStack(path: path(after: front == nil ? 1 : 0)) {
                detail.navigationDestination(for: ThreadReference.self, destination: page)
            }
        }
        .navigationSplitViewStyle(.balanced)
        #if os(iOS)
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
            onDesk(yieldsToKeyboard: true) { front }
                .modifier(TalkBelow(shell: shell, isOn: holdsTabs))
                .modifier(ListControls(shell: shell, tab: tab))
        } else {
            FirstThread(tab: tab) { thread in
                if let thread { page(thread) } else { nothing }
            }
        }
    }

    private var nothing: some View {
        onDesk {
            ContentUnavailableView("No thread open", systemImage: "bubble.left.and.text.bubble.right")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .modifier(TalkBelow(shell: shell, isOn: holdsTabs))
        .modifier(ListControls(shell: shell, tab: tab))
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

    private var visibility: Binding<NavigationSplitViewVisibility> {
        Binding {
            places.showsList ? .all : .detailOnly
        } set: {
            places.showsList = $0 != .detailOnly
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

/// Has the talk with bb below what's beside a list while that's no thread.
private struct TalkBelow: ViewModifier {
    let shell: WebShell
    let isOn: Bool

    func body(content: Content) -> some View {
        content.safeAreaInset(edge: .bottom, spacing: 0) {
            if isOn, TalkBar.isOn(shell) { TalkBar(shell: shell).atBottom }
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
