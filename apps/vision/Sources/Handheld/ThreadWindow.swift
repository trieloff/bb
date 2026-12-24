import SwiftUI

/// One thread in a window of its own, on iPad. The page's button for the list
/// takes the thread to the main window, which has it.
struct ThreadWindow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow
    @Environment(\.scenePhase) private var phase
    @AppStorage(Preference.textScale) private var textScale = 1.0
    let reference: ThreadReference?
    @State private var shell: WebShell?
    /// Whether the thread went to the main window.
    @State private var hasLeft = false

    var body: some View {
        NavigationStack {
            if let shell {
                ShellSurface(shell: shell)
                    .toolbar {
                        ToolbarItem(placement: .topBarLeading) {
                            Button("Show in the main window", systemImage: "sidebar.leading") {
                                showInMainWindow(shell)
                            }
                        }
                        PluginToolbarItems(shell: shell, placement: .topBarTrailing)
                        PageControls(shell: shell)
                    }
                    .modifier(PageBar(shell: shell))
            } else if !hasLeft {
                ContentUnavailableView(
                    "This server was removed", systemImage: "server.rack",
                    description: Text("Close this window, or add the server again."))
            }
        }
        .modifier(TalkPlace(shell: shell))
        .readsBarDirection()
        .preferredColorScheme(shell?.theme)
        .onChange(of: model.profile(reference?.profileID), initial: true) { load() }
        .onChange(of: phase) {
            guard hasLeft else { return }
            // The system keeps a closed window for a while, to bring it back if
            // the thread is opened again. The page needn't live on until then.
            if phase == .background {
                shell = nil
            } else if phase == .active, shell == nil {
                hasLeft = false
                load()
            }
        }
    }

    private func load() {
        guard let reference, let profile = model.profile(reference.profileID) else {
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

    private func showInMainWindow(_ shell: WebShell) {
        model.activate(shell.profile.id)
        model.requestedPage = .init(path: shell.path)
        openWindow(id: WindowID.main, value: MainWindowKey.only)
        if let reference { dismissWindow(id: WindowID.thread, value: reference) }
        hasLeft = true
    }
}
