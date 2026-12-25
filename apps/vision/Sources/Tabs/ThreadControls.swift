import SwiftUI

/// What the bar of a thread has besides its title.
struct ThreadControls: ToolbarContent {
    @Environment(AppModel.self) private var model
    @Environment(AppPlaces.self) private var places
    @Environment(\.barsRunDownSide) private var barsRunDownSide
    let shell: WebShell
    let tab: AppTab

    var body: some ToolbarContent {
        #if os(iOS)
            // The page keeps the title there, so its menu needs a button.
            if barsRunDownSide {
                ToolbarItem(placement: .topBarTrailing) {
                    ThreadMenuButton(shell: shell) {
                        Label("Thread actions", systemImage: "ellipsis")
                    }
                }
                .runningDownSide()
            }
            // Beside a list they're there for every tab.
            if places.isStacked || places.goesElsewhere != nil {
                // What was done needs the room on a phone, for a few seconds.
                PluginToolbarItems(
                    shell: shell, placement: .topBarTrailing,
                    showsOnlyActive: places.isStacked && !barsRunDownSide
                        && Said(model.board) != nil)
            }
            ToolbarItem(placement: .topBarTrailing) { DetailsButton(shell: shell, tab: tab) }
                .runningDownSide()
        #else
            ToolbarItem(placement: .bottomOrnament) { DetailsButton(shell: shell, tab: tab) }
        #endif
    }
}

/// Shows the details, and has them where they're neither a column nor a sheet. While
/// the page's panel is open it closes that, as nothing else in sight does.
struct DetailsButton: View {
    @Environment(AppPlaces.self) private var places
    let shell: WebShell
    let tab: AppTab

    var body: some View {
        Button(title, systemImage: "sidebar.trailing") {
            if hidesPanel { return shell.togglePanel() }
            // The keyboard would lie over them.
            if !places.hasRoomForDetails { UIApplication.stopWriting() }
            places.showsDetails.toggle()
        }
        .keyboardShortcut("i", modifiers: [.command, .option])
        .accessibilityIdentifier("details")
        .popover(isPresented: isOpen) { DetailsPanel(shell: shell) }
    }

    private var hidesPanel: Bool { places.isOnShow(in: tab) && shell.isPanelOpen == true }

    private var title: String {
        hidesPanel ? "Hide right panel" : places.showsDetails ? "Hide details" : "Details"
    }

    private var isOpen: Binding<Bool> {
        Binding {
            places.showsDetails && !places.isStacked && !places.hasRoomForDetails
                && places.isOnShow(in: tab)
        } set: { isShown in
            if !isShown, !places.isStacked, !places.hasRoomForDetails {
                places.showsDetails = false
            }
        }
    }
}
