import SwiftUI

/// One thread in a window of its own, on iPad. The page's button for the list
/// takes the thread to the main window, which has it.
struct ThreadWindow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow
    @AppStorage(Preference.textScale) private var textScale = 1.0
    let reference: ThreadReference?
    @State private var shell: WebShell?

    var body: some View {
        NavigationStack {
            if let shell {
                ShellSurface(shell: shell)
                    .navigationTitle(shell.title)
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button("Show in the main window", systemImage: "sidebar.leading") {
                                showInMainWindow(shell)
                            }
                        }
                        PageMenuItems(shell: shell)
                    }
                    .modifier(PageBar(shell: shell))
            } else {
                ContentUnavailableView(
                    "This server was removed", systemImage: "server.rack",
                    description: Text("Close this window, or add the server again."))
            }
        }
        .readsBarDirection()
        .preferredColorScheme(shell?.theme)
        .onChange(of: model.profile(reference?.profileID), initial: true) { _, profile in
            guard let profile, let reference else {
                shell = nil
                return
            }
            guard shell?.profile != profile else { return }
            let next = WebShell(
                profile: profile, path: reference.path, model: model,
                style: PageStyle(usesGlass: false), textScale: textScale)
            next.onOpenThread = { openWindow(id: WindowID.thread, value: $0) }
            next.onToggleList = { [weak next] in next.map(showInMainWindow) }
            shell = next
        }
    }

    private func showInMainWindow(_ shell: WebShell) {
        model.activate(shell.profile.id)
        model.requestedPath = shell.path
        openWindow(id: WindowID.main, value: MainWindowKey.only)
        if let reference { dismissWindow(id: WindowID.thread, value: reference) }
    }
}
