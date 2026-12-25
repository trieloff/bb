import SwiftUI

/// Where what there is to know about a thread shows: in a column beside it where
/// there's room for one, and otherwise over it, for as long as it's needed. The
/// column is in the thread's page, below its bar, and only takes of its safe area.
/// If something gets narrower as the first tab is built, an iPad pushes all of it
/// down by the height of a bar. So does the system's own inspector.
struct DetailsPlace: ViewModifier {
    @Environment(AppPlaces.self) private var places
    let shell: WebShell
    let tab: AppTab
    /// The one whose page it's in, where others may be behind it; nil around all
    /// of them.
    var thread: ThreadReference?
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
        .onChange(of: isOnShow ? shell.isPanelOpen : nil) { _, isOpen in
            if let isOpen { places.panelDidChange(isOpen: isOpen) }
        }
    }

    private var edgedColumn: some View {
        HStack(spacing: 0) {
            Divider().ignoresSafeArea()
            column
        }
        .transition(.move(edge: .trailing))
    }

    private var column: some View {
        ScrollView { ThreadDetails(shell: shell).padding(16) }
            #if os(visionOS)
                .frame(width: 340)
            #else
                .frame(width: 320)
                .background { Rectangle().fill(Shade.ground).ignoresSafeArea() }
            #endif
    }

    private var isOnShow: Bool {
        places.isOnShow(in: tab) && (thread == nil || thread == places.thread)
    }

    /// Nil while another tab decides.
    private var hasRoom: Bool? {
        guard isOnShow, size != .zero else { return nil }
        return !places.isStacked && Self.hasRoom(in: size)
    }

    /// The messages need some room, too, and on an upright iPad all there is. Beside
    /// the list, what a big one has left when it lies is about square.
    static func hasRoom(in size: CGSize) -> Bool {
        size.width >= 780 && size.width > size.height * 0.9
    }

    private func isPresented(beside isBeside: Bool) -> Binding<Bool> {
        Binding {
            places.showsDetails && isOnShow && places.hasRoomForDetails == isBeside
                && !(isBeside && places.panelHasColumn)
        } set: { isShown in
            if isOnShow, places.hasRoomForDetails == isBeside { places.showsDetails = isShown }
        }
    }
}

/// The details over the thread.
struct DetailsPanel: View {
    @Environment(AppPlaces.self) private var places
    let shell: WebShell

    var body: some View {
        Panel(title: "Details", height: 640) {
            ThreadDetails(shell: shell) { places.showsDetails = false }
        }
    }
}
