import SwiftUI

/// What the bar of a thread has besides its title.
struct ThreadControls: ToolbarContent {
    @Environment(AppModel.self) private var model
    @Environment(AppPlaces.self) private var places
    @Environment(\.barsRunDownSide) private var barsRunDownSide
    let shell: WebShell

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
            ToolbarItem(placement: .topBarTrailing) { DetailsButton() }.runningDownSide()
        #else
            ToolbarItem(placement: .bottomOrnament) { DetailsButton() }
        #endif
    }
}

struct DetailsButton: View {
    @Environment(AppPlaces.self) private var places

    var body: some View {
        Button(
            places.showsDetails ? "Hide details" : "Details", systemImage: "sidebar.trailing"
        ) { places.showsDetails.toggle() }
        .keyboardShortcut("i", modifiers: [.command, .option])
        .accessibilityIdentifier("details")
    }
}
