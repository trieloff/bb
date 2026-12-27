import SwiftUI

/// The main window's controls, in an ornament below it.
struct RoomControls: ToolbarContent {
    let shell: WebShell

    var body: some ToolbarContent {
        PluginToolbarItems(shell: shell, placement: .bottomOrnament)
        ToolbarItemGroup(placement: .bottomOrnament) {
            NewThreadButton(shell: shell)
            OwnWindowButton()
            OverviewToggle()
            SettingsMenu(shell: shell)
        }
    }
}

private struct OwnWindowButton: View {
    @Environment(AppPlaces.self) private var places
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button("Open in its own window", systemImage: "macwindow.badge.plus") {
            if let thread = places.thread { openWindow(id: WindowID.thread, value: thread) }
        }
        .disabled(places.thread == nil)
        .accessibilityIdentifier("open-current-thread-in-window")
    }
}

/// Shows and hides the coordinators in the room.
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
                openWindow(id: WindowID.overview, value: RoomKey.only)
            } else {
                dismissWindow(id: WindowID.overview, value: RoomKey.only)
            }
        }
    }
}

/// Puts the eye on the table, and takes it away.
struct EyeToggle: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow

    var body: some View {
        Toggle("Eye", systemImage: "eye", isOn: isOpen).accessibilityIdentifier("eye")
    }

    private var isOpen: Binding<Bool> {
        Binding { model.isEyeOpen } set: { isOpen in
            if isOpen {
                openWindow(id: WindowID.eye, value: RoomKey.only)
            } else {
                dismissWindow(id: WindowID.eye, value: RoomKey.only)
            }
        }
    }
}
