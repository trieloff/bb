import SwiftUI

/// One thread in a window of its own, to leave anywhere in the room.
struct ThreadWindow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @AppStorage(Preference.glass) private var usesGlass = true
    @AppStorage(Preference.textScale) private var textScale = 1.0
    let reference: ThreadReference?
    @State private var shell: WebShell?
    @State private var places = AppPlaces(tab: AppPlaces.tabOfWindow)

    var body: some View {
        Group {
            if let shell, let reference {
                ThreadFrame(shell: shell, reference: reference) { controls(shell) }
            } else {
                ContentUnavailableView(
                    "This server was removed", systemImage: "server.rack",
                    description: Text("Close this window, or add the server again."))
            }
        }
        .modifier(TalkStage(shell: shell))
        .environment(places)
        .frame(minWidth: 520, minHeight: 480)
        .onChange(of: model.profile(reference?.profileID), initial: true) { _, profile in
            guard let profile, let reference else {
                shell = nil
                return
            }
            guard shell?.profile != profile else { return }
            let next = WebShell(
                profile: profile, path: reference.path, model: model,
                style: PageStyle(usesGlass: usesGlass), textScale: textScale)
            next.onOpenThread = { openWindow(id: WindowID.thread, value: $0) }
            places = AppPlaces(tab: AppPlaces.tabOfWindow)
            places.open(reference)
            places.goesElsewhere = {
                model.activate(reference.profileID)
                model.requestedVisit = $0
                openWindow(id: WindowID.main)
            }
            shell = next
        }
    }

    @ToolbarContentBuilder
    private func controls(_ shell: WebShell) -> some ToolbarContent {
        ToolbarItemGroup(placement: .bottomOrnament) {
            Button("Show in the main window", systemImage: "sidebar.leading") {
                model.activate(shell.profile.id)
                model.requestedPage = .init(path: shell.path)
                openWindow(id: WindowID.main)
            }
            Menu("More", systemImage: "ellipsis") {
                Button("Reload", systemImage: "arrow.clockwise") { Task { await shell.reload() } }
                AppearanceMenuItems()
            }
        }
        PluginToolbarItems(shell: shell, placement: .bottomOrnament)
    }
}
