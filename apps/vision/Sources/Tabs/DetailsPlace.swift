import SwiftUI

/// Where what there is to know about a thread shows: over the thread, which keeps its
/// place, for as long as it's needed. Apple Vision Pro has a column for it beside the
/// thread, where there's room for one. The column has a navigation stack of its
/// own, so it stands beside the thread's and not in it: one stack in another quits
/// the app.
struct DetailsPlace: ViewModifier {
    @Environment(AppPlaces.self) private var places
    let shell: WebShell
    let tab: AppTab
    #if os(visionOS)
        /// What a list beside the thread takes of the room.
        var listWidth = 0.0
        @State private var size = CGSize.zero
    #endif

    func body(content: Content) -> some View {
        Group {
            if places.isStacked {
                content.presentsSheet(isPresented: isPresented(beside: false)) {
                    DetailsPanel(shell: shell)
                }
            } else {
                #if os(visionOS)
                    beside(content)
                #else
                    // A column would take the bar beside the camera of an iPhone Duo from the
                    // thread. A popover would open beside the camera, and upright that leaves
                    // it a strip.
                    content.overlay { DetailsCard(shell: shell, isOnShow: isOnShow) }
                #endif
            }
        }
        .onChange(of: hasRoom, initial: true) { _, hasRoom in
            if let hasRoom { places.hasRoomForDetails = hasRoom }
        }
        .modifier(TakesPanel(shell: shell, isOnShow: isOnShow))
    }

    private var isOnShow: Bool { places.isOnShow(in: tab) }

    private func isPresented(beside isBeside: Bool) -> Binding<Bool> {
        Binding {
            places.showsDetails && isOnShow && places.hasRoomForDetails == isBeside
        } set: { isShown in
            if isOnShow, places.hasRoomForDetails == isBeside { places.showsDetails = isShown }
        }
    }

    #if os(iOS)
        private var hasRoom: Bool? { isOnShow ? false : nil }
    #else
        private func beside(_ content: Content) -> some View {
            let isBeside = isPresented(beside: true).wrappedValue
            return HStack(spacing: 0) {
                content
                if isBeside { Color.clear.frame(width: Self.width) }
            }
            // The glass of the one would show the other.
            .opacity(isBeside && isMaximized ? 0 : 1)
            .accessibilityHidden(isBeside && isMaximized)
            .overlay(alignment: .trailing) {
                if isBeside { column.transition(.move(edge: .trailing)) }
            }
            .animation(.unlessStill(.large), value: isBeside)
            .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
        }

        private var column: some View {
            HStack(spacing: 0) {
                Divider().ignoresSafeArea()
                Group {
                    if let thread = places.thread { RightSidebar(shell: shell, thread: thread) }
                }
                .frame(maxWidth: isMaximized ? .infinity : Self.width)
                .background { Ground() }
            }
        }

        private static var width: Double { 340 }
        private var isMaximized: Bool {
            places.thread.map { shell.side.room(for: $0).isMaximized } == true
        }

        /// Nil while another tab decides.
        private var hasRoom: Bool? {
            guard isOnShow, size != .zero else { return nil }
            return !places.isStacked
                && Self.hasRoom(in: CGSize(width: size.width - listWidth, height: size.height))
        }

        /// The messages need some, too.
        static func hasRoom(in size: CGSize) -> Bool {
            size.width >= 780 && size.width > size.height * 0.9
        }
    #endif
}

#if os(iOS)
    /// The details over the thread of an open iPhone Duo, as wide as an iPad's. Standing like a
    /// laptop, they keep to the upper half.
    private struct DetailsCard: View {
        @Environment(AppPlaces.self) private var places
        let shell: WebShell
        let isOnShow: Bool
        @State private var fold: Fold?

        var body: some View {
            let isShown = isOnShow && places.listPlace != nil && places.showsDetails
            GeometryReader { proxy in
                ZStack {
                    if isShown { SidebarVeil { places.showsDetails = false } }
                    // Below the tabs it would be out of reach.
                    FloatingCard(
                        edge: .trailing, isShown: isShown,
                        width: isMaximized ? proxy.size.width - 2 * FloatingRoom.margin : FloatingRoom.sidebar,
                        edges: []
                    ) {
                        if let thread = places.thread, places.listPlace != nil {
                            RightSidebar(shell: shell, thread: thread)
                        } else {
                            Color.clear
                        }
                    }
                }
                .frame(height: fold.map { $0.frame.minY })
            }
            .allowsHitTesting(isShown)
            .animation(.unlessStill(.snappy), value: isShown)
            .onFoldChange { fold = $0?.direction == .across ? $0 : nil }
        }

        private var isMaximized: Bool {
            places.thread.map { shell.side.room(for: $0).isMaximized } == true
        }
    }
#endif

/// Has the app show what the page opens in its own panel.
struct TakesPanel: ViewModifier {
    let shell: WebShell
    let isOnShow: Bool

    func body(content: Content) -> some View {
        content.onChange(of: isOnShow && shell.toolbar.header?.panel?.isOpen == true) { _, isOpen in
            if isOpen { Task { await shell.side.takeOver() } }
        }
    }
}

/// The details over the thread.
struct DetailsPanel: View {
    @Environment(AppPlaces.self) private var places
    let shell: WebShell
    @State private var detent = PresentationDetent.medium

    var body: some View {
        if let thread = places.thread {
            #if os(visionOS)
                let isMaximized = shell.side.room(for: thread).isMaximized
            #endif
            RightSidebar(shell: shell, thread: thread)
                #if os(visionOS)
                    .frame(width: isMaximized ? 1000 : 480, height: isMaximized ? 860 : 780)
                #else
                    // Its cards are white, and so is a sheet once it's all the way up.
                    .background {
                        Ground()
                            .opacity(detent == .large ? 1 : 0)
                            .animation(.swap, value: detent)
                    }
                    .presentationDetents([.medium, .large], selection: $detent)
                    .presentationBackgroundInteraction(.enabled(upThrough: .medium))
                #endif
        }
    }
}
