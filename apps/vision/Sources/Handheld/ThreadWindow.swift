import SwiftUI

/// One thread in a window of its own, on iPad.
struct ThreadWindow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow
    @Environment(\.scenePhase) private var phase
    @AppStorage(Preference.textScale) private var textScale = 1.0
    let reference: ThreadReference?
    @State private var shell: WebShell?
    @State private var places = AppPlaces(tab: AppPlaces.tabOfWindow)
    /// Whether the thread went to the main window.
    @State private var hasLeft = false

    var body: some View {
        Group {
            if let shell, let reference {
                ThreadFrame(shell: shell, reference: reference) {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Show in main window", systemImage: Self.symbol) {
                            showInMainWindow(shell)
                        }
                    }
                }
            } else if !hasLeft {
                ContentUnavailableView("This server was removed", systemImage: "server.rack")
            }
        }
        .modifier(TalkStage(shell: shell))
        .environment(places)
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

    #if targetEnvironment(macCatalyst)
        /// The other one shows a sidebar there.
        private static let symbol = "macwindow"
    #else
        private static let symbol = "sidebar.leading"
    #endif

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
        places = AppPlaces(tab: AppPlaces.tabOfWindow)
        places.open(reference)
        places.goesElsewhere = {
            model.activate(reference.profileID)
            model.requestedVisit = $0
            openWindow(id: WindowID.main, value: MainWindowKey.only)
        }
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
