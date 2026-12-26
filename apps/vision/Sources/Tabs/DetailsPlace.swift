import SwiftUI

/// Where what there is to know about a thread shows: in a column beside it where
/// there's room for one, and otherwise over it, for as long as it's needed. The
/// column has a navigation stack of its own, so it stands beside the thread's and
/// not in it: one stack in another quits the app.
struct DetailsPlace: ViewModifier {
    @Environment(AppPlaces.self) private var places
    let shell: WebShell
    let tab: AppTab
    /// What a list beside the thread takes of the room.
    var listWidth = 0.0
    @State private var size = CGSize.zero

    func body(content: Content) -> some View {
        Group {
            if places.isStacked {
                content.sheet(isPresented: isPresented(beside: false)) {
                    DetailsPanel(shell: shell)
                }
            } else {
                let isBeside = isPresented(beside: true).wrappedValue
                Group {
                    #if os(visionOS)
                        HStack(spacing: 0) {
                            content
                            if isBeside { edgedColumn }
                        }
                    #else
                        content.safeAreaInset(edge: .trailing, spacing: 0) {
                            if isBeside { edgedColumn }
                        }
                    #endif
                }
                .animation(.default, value: isBeside)
            }
        }
        .background {
            // Not of what a keyboard leaves, or an upright iPad would be a wide one.
            Color.clear.ignoresSafeArea(.keyboard)
                .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
        }
        .onChange(of: hasRoom, initial: true) { _, hasRoom in
            if let hasRoom { places.hasRoomForDetails = hasRoom }
        }
        .modifier(TakesPanel(shell: shell, isOnShow: isOnShow))
    }

    private var edgedColumn: some View {
        HStack(spacing: 0) {
            Divider().ignoresSafeArea()
            column
        }
        .transition(.move(edge: .trailing))
    }

    private var column: some View {
        sidebar
            #if os(visionOS)
                .frame(width: 340)
            #else
                .frame(width: 320)
                .background { Rectangle().fill(Shade.ground).ignoresSafeArea() }
            #endif
    }

    @ViewBuilder
    private var sidebar: some View {
        if let thread = places.thread { RightSidebar(shell: shell, thread: thread) }
    }

    private var isOnShow: Bool { places.isOnShow(in: tab) }

    /// Nil while another tab decides.
    private var hasRoom: Bool? {
        guard isOnShow, size != .zero else { return nil }
        return !places.isStacked
            && Self.hasRoom(in: CGSize(width: size.width - listWidth, height: size.height))
    }

    /// The messages need some room, too, and on an upright iPad all there is. Beside
    /// the list, what a big one has left when it lies is about square.
    static func hasRoom(in size: CGSize) -> Bool {
        size.width >= 780 && size.width > size.height * 0.9
    }

    private func isPresented(beside isBeside: Bool) -> Binding<Bool> {
        Binding {
            places.showsDetails && isOnShow && places.hasRoomForDetails == isBeside
        } set: { isShown in
            if isOnShow, places.hasRoomForDetails == isBeside { places.showsDetails = isShown }
        }
    }
}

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
            RightSidebar(shell: shell, thread: thread)
                #if os(visionOS)
                    .frame(width: 480, height: 780)
                #else
                    // The size of a popover; a sheet has its own.
                    .frame(idealWidth: 380, idealHeight: 640)
                    // Its cards are white, and so is a sheet once it's all the way up.
                    .background {
                        Rectangle().fill(Shade.ground).ignoresSafeArea()
                            .opacity(detent == .large ? 1 : 0)
                            .animation(.default, value: detent)
                    }
                    .presentationDetents([.medium, .large], selection: $detent)
                    .presentationBackgroundInteraction(.enabled(upThrough: .medium))
                #endif
        }
    }
}
