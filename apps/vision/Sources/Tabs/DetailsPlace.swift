import SwiftUI

/// Where what there is to know about a thread shows: in a column beside it where
/// there's room for one, and otherwise over it, for as long as it's needed. It
/// goes around the thread's navigation stack, whose bar the system's column would
/// otherwise keep to itself.
struct DetailsPlace: ViewModifier {
    @Environment(AppPlaces.self) private var places
    let shell: WebShell
    let tab: AppTab
    @State private var size = CGSize.zero

    func body(content: Content) -> some View {
        Group {
            if places.isStacked {
                content.sheet(isPresented: isPresented(beside: false)) {
                    DetailsPanel(shell: shell)
                }
            } else {
                let isBeside = isPresented(beside: true)
                #if os(visionOS)
                    // The system has no inspector there.
                    HStack(spacing: 0) {
                        content
                        if isBeside.wrappedValue {
                            Divider()
                            column.frame(width: 340).transition(.move(edge: .trailing))
                        }
                    }
                    .animation(.default, value: isBeside.wrappedValue)
                #else
                    content.inspector(isPresented: isBeside) {
                        column.inspectorColumnWidth(min: 270, ideal: 320, max: 400)
                    }
                #endif
            }
        }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
        .onChange(of: hasRoom, initial: true) { _, hasRoom in
            if let hasRoom { places.hasRoomForDetails = hasRoom }
        }
    }

    private var column: some View {
        ScrollView { ThreadDetails(shell: shell).padding(16) }
    }

    private var isOnShow: Bool { places.isOnShow(in: tab) }

    /// The messages need some room, too, and on an upright iPad all there is. Nil
    /// while another tab decides.
    private var hasRoom: Bool? {
        guard isOnShow, size != .zero else { return nil }
        return !places.isStacked && size.width >= 780 && size.width > size.height
    }

    private func isPresented(beside isBeside: Bool) -> Binding<Bool> {
        Binding {
            places.showsDetails && isOnShow && places.hasRoomForDetails == isBeside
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
