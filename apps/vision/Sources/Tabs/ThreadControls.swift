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
            // Beside a list they're there for every tab.
            if places.isStacked || places.goesElsewhere != nil {
                // What was done needs the room on a phone, for a few seconds.
                PluginToolbarItems(
                    shell: shell, placement: .topBarTrailing,
                    showsOnlyActive: places.isStacked && !barsRunDownSide
                        && Said(model.board) != nil,
                    isOnPicture: isOnPicture, showsOne: isShort)
            }
            #if !targetEnvironment(macCatalyst)
                if !isShort || shell.toolbar.items.isEmpty {
                    ToolbarItem(placement: .topBarTrailing) {
                        DetailsButton(shell: shell, tab: tab)
                            .signInBar { [shell] in shell.isBarOnPicture }
                    }
                    .runningDownSide()
                }
            #endif
        #else
            ToolbarItem(placement: .bottomOrnament) { DetailsButton(shell: shell, tab: tab) }
        #endif
    }

    /// Between the camera and the arrow, which the keyboard pushes up on a closed iPhone
    /// Duo, there's only room for one button besides the one back.
    private var isShort: Bool { barsRunDownSide && places.isStacked && shell.room < 400 }

    /// The Mac's bar sees to its signs itself.
    private var isOnPicture: (() -> Bool)? {
        #if targetEnvironment(macCatalyst)
            nil
        #else
            { [shell] in shell.isBarOnPicture }
        #endif
    }
}

/// Shows the details. On Apple Vision Pro it has them where they're neither a column nor a sheet.
struct DetailsButton: View {
    @Environment(AppPlaces.self) private var places
    let shell: WebShell
    let tab: AppTab

    var body: some View {
        Button(places.showsDetails ? "Hide details" : "Details", systemImage: "sidebar.trailing") {
            // The keyboard would lie over them.
            if !places.hasRoomForDetails { UIApplication.stopWriting() }
            places.toggle(\.showsDetails)
        }
        .keyboardShortcut("i", modifiers: [.command, .option])
        .accessibilityIdentifier("details")
        #if os(visionOS)
            .presentsPopover(isPresented: isOpen) { DetailsPanel(shell: shell) }
        #endif
    }

    #if os(visionOS)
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
    #endif
}
