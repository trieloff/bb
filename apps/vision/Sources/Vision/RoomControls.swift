import SwiftUI

/// The main window's controls, in an ornament below it.
struct RoomControls: ToolbarContent {
    let shell: WebShell

    var body: some ToolbarContent {
        PluginToolbarItems(shell: shell, placement: .bottomOrnament)
        ToolbarItemGroup(placement: .bottomOrnament) {
            NewThreadButton()
            OwnWindowButton()
            OverviewToggle()
            PersonMenu(shell: shell)
        }
    }
}

private struct OwnWindowButton: View {
    @Environment(AppPlaces.self) private var places
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button("Open in its own window", systemImage: "macwindow.badge.plus") {
            if let thread = places.threadOnShow { openWindow(id: WindowID.thread, value: thread) }
        }
        .disabled(places.threadOnShow == nil)
        .accessibilityIdentifier("open-current-thread-in-window")
    }
}

/// Shows and hides the tray of coordinators.
private struct OverviewToggle: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow

    var body: some View {
        Toggle(
            model.board.decisions == nil ? "Projects" : "Coordinators",
            systemImage: "square.stack.3d.up.fill", isOn: isOpen
        )
        .accessibilityIdentifier("overview")
    }

    private var isOpen: Binding<Bool> {
        Binding { model.isOverviewOpen } set: { isOpen in
            if isOpen {
                openWindow(id: WindowID.overview, value: OverviewKey.only)
            } else {
                dismissWindow(id: WindowID.overview, value: OverviewKey.only)
            }
        }
    }
}
