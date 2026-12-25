import SwiftUI

/// Where what there is to know about a thread shows: in a column beside it where
/// there's room for one, and otherwise over it, for as long as it's needed. It
/// goes around all of the navigation, or the next thread would lie over both. It
/// isn't the system's inspector: that pushes everything down by the height of a
/// bar in the tab that's built first.
struct DetailsPlace: ViewModifier {
    @Environment(AppPlaces.self) private var places
    let shell: WebShell
    let tab: AppTab
    /// What the list beside the thread takes.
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
                HStack(spacing: 0) {
                    content
                    if isBeside {
                        Divider().ignoresSafeArea()
                        column.transition(.move(edge: .trailing))
                    }
                }
                .animation(.default, value: isBeside)
            }
        }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
        .onChange(of: hasRoom, initial: true) { _, hasRoom in
            if let hasRoom { places.hasRoomForDetails = hasRoom }
        }
        .onChange(of: isOnShow ? shell.isPanelOpen : nil) { _, isOpen in
            if let isOpen { places.panelDidChange(isOpen: isOpen) }
        }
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

    private var isOnShow: Bool { places.isOnShow(in: tab) }

    /// The messages need some room, too, and on an upright iPad all there is. Nil
    /// while another tab decides.
    private var hasRoom: Bool? {
        guard isOnShow, size != .zero else { return nil }
        let width = size.width - listWidth
        return !places.isStacked && width >= 780 && width > size.height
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
