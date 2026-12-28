#if os(iOS)
    import SwiftUI

    /// The window of an iPad: the thread, or the card in front of the Inbox. Over it
    /// float the lists with their tabs on one side, and what there is to know about
    /// the thread on the other. Neither moves what's below them, only the buttons in
    /// its bar make way.
    struct FloatingFrame<Lists: View>: View {
        @Environment(AppPlaces.self) private var places
        let shell: WebShell
        @ViewBuilder let lists: Lists

        var body: some View {
            stack
                .modifier(FloatingSidebars(shell: shell, tab: places.tab) { lists })
        }

        private var stack: some View {
            let front = places.tab == .inbox ? InboxFront(shell: shell, places: places) : nil
            return NavigationStack(path: path(after: front == nil ? 1 : 0)) {
                Group {
                    if let front {
                        front.modifier(TalkBelow(shell: shell)).modifier(KeepsPlace())
                    } else if let thread = places.path(in: places.tab).first {
                        pane(thread)
                    } else {
                        NoThread().modifier(TalkBelow(shell: shell)).modifier(KeepsPlace())
                    }
                }
                .modifier(FloatingControls(shell: shell, tab: places.tab))
                .navigationDestination(for: ThreadReference.self) { thread in
                    pane(thread).modifier(FloatingControls(shell: shell, tab: places.tab))
                }
            }
        }

        private func pane(_ thread: ThreadReference) -> some View {
            ThreadPane(shell: shell, tab: places.tab, thread: thread)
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

    /// The sidebars of a window over what's in it.
    struct FloatingSidebars<Lists: View>: ViewModifier {
        @Environment(AppPlaces.self) private var places
        let shell: WebShell
        let tab: AppTab
        /// A window with only one thread has none.
        @ViewBuilder let lists: Lists

        func body(content: Content) -> some View {
            GeometryReader { proxy in
                let room = FloatingRoom(in: proxy.size.width)
                ZStack {
                    content.environment(
                        \.barInsets,
                        BarInsets(
                            leading: showsList ? room.side : WindowButtons.width,
                            trailing: showsDetails ? room.side : 0))
                        // It would show around the edges.
                        .opacity(isMaximized ? 0 : 1)
                        .accessibilityHidden(isMaximized)
                    if !room.isBeside, showsList || showsDetails { veil }
                    FloatingCard(edge: .leading, isShown: showsList, isCovered: isMaximized) { lists }
                    FloatingCard(
                        edge: .trailing, isShown: showsDetails,
                        width: isMaximized
                            ? proxy.size.width - 2 * FloatingRoom.margin : FloatingRoom.sidebar
                    ) { details }
                }
                .background { Ground() }
                .animation(.snappy, value: showsList)
                .animation(.snappy, value: showsDetails)
                .environment(\.floatingRoom, room)
                .onChange(of: room, initial: true) { _, room in
                    places.floatSidebars(beside: room.isBeside)
                }
            }
            .modifier(TakesPanel(shell: shell, isOnShow: isOnShow))
        }

        private var isOnShow: Bool { places.isOnShow(in: tab) }
        private var showsList: Bool { Lists.self != EmptyView.self && places.showsList }
        private var showsDetails: Bool { isOnShow && places.showsDetails }
        private var isMaximized: Bool {
            showsDetails && places.thread.map { shell.side.room(for: $0).isMaximized } == true
        }

        /// Closes what lies over the thread with a tap beside it.
        private var veil: some View {
            Rectangle().fill(.black.opacity(0.16)).ignoresSafeArea()
                .contentShape(.rect)
                .onTapGesture { places.uncoverThread() }
                .accessibilityElement()
                .accessibilityLabel("Close sidebar")
                .accessibilityAddTraits(.isButton)
                .transition(.opacity)
        }

        @ViewBuilder
        private var details: some View {
            if let thread = places.thread { RightSidebar(shell: shell, thread: thread) } else { Color.clear }
        }
    }

    extension FloatingSidebars where Lists == EmptyView {
        init(shell: WebShell, tab: AppTab) { self.init(shell: shell, tab: tab) { EmptyView() } }
    }

    /// One sidebar. Out of sight it's kept as it was.
    private struct FloatingCard<Content: View>: View {
        let edge: HorizontalEdge
        let isShown: Bool
        /// Whether the other one is over it.
        var isCovered = false
        var width = FloatingRoom.sidebar
        @ViewBuilder let content: Content

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: FloatingRoom.corner, style: .continuous)
            content
                .frame(width: width)
                .frame(maxHeight: .infinity)
                .background(Shade.ground)
                .clipShape(shape)
                .overlay { shape.strokeBorder(.quaternary, lineWidth: 0.5).allowsHitTesting(false) }
                .shadow(color: .black.opacity(isShown ? 0.16 : 0), radius: 18, y: 6)
                .padding(FloatingRoom.margin)
                .ignoresSafeArea(.container, edges: Self.edges)
                .ignoresSafeArea(.keyboard)
                .frame(maxWidth: .infinity, alignment: edge == .leading ? .leading : .trailing)
                .offset(x: isShown ? 0 : edge == .leading ? -Self.way : Self.way)
                .accessibilityHidden(!isShown || isCovered)
                .environment(\.horizontalSizeClass, .compact)
        }

        /// On the Mac the window's own buttons lie over it.
        #if targetEnvironment(macCatalyst)
            private static var edges: Edge.Set { .vertical }
        #else
            private static var edges: Edge.Set { .bottom }
        #endif

        private static var way: Double { FloatingRoom.sidebar + 2 * FloatingRoom.margin + 20 }
    }

    /// Keeps VoiceOver out of the tabs while they're out of sight. The system's own
    /// views aren't told by SwiftUI.
    struct TabsCurtain: UIViewControllerRepresentable {
        let isClosed: Bool

        func makeUIViewController(context: Context) -> UIViewController {
            let controller = UIViewController()
            controller.view.isUserInteractionEnabled = false
            return controller
        }

        func updateUIViewController(_ controller: UIViewController, context: Context) {
            Task { controller.tabBarController?.view.accessibilityElementsHidden = isClosed }
        }
    }

    /// What the bar in the middle has besides the thread's own.
    private struct FloatingControls: ViewModifier {
        @Environment(AppPlaces.self) private var places
        @Environment(\.colorScheme) private var colorScheme
        let shell: WebShell
        let tab: AppTab

        func body(content: Content) -> some View {
            let signs = Color.signs(
                isOnPicture: places.thread != nil && shell.isBarOnPicture, in: colorScheme)
            content
                .showsOnlyBarButtons()
                .background {
                    Color.clear.onGeometryChange(for: Double.self) { $0.frame(in: .global).minY } action: {
                        if tab == places.tab { places.barEnd = $0 }
                    }
                }
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) { ListToggle().tint(signs) }
                    if !places.showsList {
                        ToolbarItem(placement: .topBarLeading) { NewThreadButton(shell: shell).tint(signs) }
                    }
                    if tab == .inbox, let origin = places.origin {
                        ToolbarSpacer(.fixed, placement: .topBarLeading)
                        ToolbarItem(placement: .topBarLeading) {
                            BackToOrigin(thread: origin.thread).tint(signs)
                        }
                    }
                    PluginToolbarItems(shell: shell, placement: .topBarTrailing) { [places, shell] in
                        places.thread != nil && shell.isBarOnPicture
                    }
                }
        }
    }

    /// Shows and hides the lists. While they're hidden, the button tells how many
    /// things wait in the Inbox.
    private struct ListToggle: View {
        @Environment(AppModel.self) private var model
        @Environment(AppPlaces.self) private var places

        var body: some View {
            Button(places.showsList ? "Hide Sidebar" : "Show Sidebar", systemImage: "sidebar.leading") {
                // The keyboard would lie over them.
                if places.coversThread { UIApplication.stopWriting() }
                places.showsList.toggle()
            }
            .badge(places.showsList ? 0 : model.board.desk.attention?.stops.count ?? 0)
        }
    }

    /// Has the talk with bb below what's in the middle while that's no thread.
    struct TalkBelow: ViewModifier {
        let shell: WebShell

        func body(content: Content) -> some View {
            content.safeAreaInset(edge: .bottom, spacing: 0) {
                if TalkBar.isOn(shell) { TalkBar(shell: shell).atBottom }
            }
        }
    }
#endif
