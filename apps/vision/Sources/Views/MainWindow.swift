import SwiftUI

/// The active server: its threads beside its web app, with the window's
/// controls in an ornament below.
struct MainWindow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @AppStorage(Preference.glass) private var usesGlass = true
    @AppStorage(Preference.textScale) private var textScale = 1.0
    @SceneStorage("dimsSurroundings") private var dimsSurroundings = false
    @SceneStorage("path") private var storedPath = "/"
    @SceneStorage("pathServer") private var storedServer = ""
    @State private var shell: WebShell?
    @State private var columns = NavigationSplitViewVisibility.all

    var body: some View {
        @Bindable var model = model
        Group {
            if model.activeProfile == nil {
                WelcomeView()
            } else {
                browser
            }
        }
        .frame(minWidth: 900, minHeight: 600)
        .preferredSurroundingsEffect(dimsSurroundings ? .dark : nil)
        .sheet(isPresented: $model.isShowingServers) { ServersView() }
        .onOpenURL { follow($0) }
        #if DEBUG
            // The Simulator asks before it opens a link, so scripts pass theirs
            // at launch: -openLinks "bbvision://agents bbvision://window/…".
            .task {
                let links = UserDefaults.standard.string(forKey: "openLinks") ?? ""
                for link in links.split(separator: " ") {
                    try? await Task.sleep(for: .seconds(2))
                    URL(string: String(link)).map(follow)
                }
            }
        #endif
        .onChange(of: model.activeProfile, initial: true) { _, profile in show(profile) }
        .onChange(of: model.requestedPath) { _, path in
            guard let path else { return }
            shell?.open(path)
            model.requestedPath = nil
        }
        .onChange(of: shell?.path) { _, path in
            guard let path, let shell else { return }
            storedPath = path
            storedServer = shell.profile.id
        }
    }

    private func follow(_ url: URL) {
        switch AppModel.link(url) {
        case .pair(let pairing):
            model.offeredPairing = pairing
            model.isShowingServers = true
        case .agents:
            openWindow(id: WindowID.agents, value: AgentsBoard.all)
        case .thread(let path):
            if let id = model.activeProfileID, let thread = ThreadReference(profileID: id, path: path) {
                openWindow(id: WindowID.thread, value: thread)
            }
        case .page(let path):
            model.requestedPath = path
        case nil:
            break
        }
    }

    private func show(_ profile: ServerProfile?) {
        guard let profile else {
            shell = nil
            return
        }
        guard shell?.profile != profile else { return }
        let next = WebShell(
            profile: profile, path: storedServer == profile.id ? storedPath : "/", model: model,
            style: PageStyle(usesGlass: usesGlass), textScale: textScale)
        next.onOpenThread = { openWindow(id: WindowID.thread, value: $0) }
        shell = next
    }

    private var selection: Binding<String?> {
        Binding {
            shell?.thread?.threadID
        } set: { id in
            guard let id, let profile = model.activeProfile,
                let thread = model.board.threads.first(where: { $0.id == id })
            else { return }
            shell?.open(
                ThreadReference(
                    profileID: profile.id, threadID: id, projectID: thread.projectID
                ).path)
        }
    }

    private var browser: some View {
        NavigationSplitView(columnVisibility: $columns) {
            ThreadSidebar(selection: selection)
                .navigationTitle(model.activeProfile?.label ?? "bb")
                .navigationSplitViewColumnWidth(min: 320, ideal: 360, max: 460)
        } detail: {
            if let shell {
                ShellSurface(shell: shell)
                    .toolbarVisibility(.hidden, for: .navigationBar)
                    .toolbar { controls(shell) }
            }
        }
    }

    @ToolbarContentBuilder
    private func controls(_ shell: WebShell) -> some ToolbarContent {
        ToolbarItemGroup(placement: .bottomOrnament) {
            Button("Back", systemImage: "chevron.backward") { shell.goBack() }
                .disabled(!shell.canGoBack)
                .keyboardShortcut("[", modifiers: .command)
            Button("New thread", systemImage: "square.and.pencil") { shell.open("/") }
                .keyboardShortcut("n", modifiers: .command)
            Button("Open in its own window", systemImage: "macwindow.badge.plus") {
                if let thread = shell.thread { openWindow(id: WindowID.thread, value: thread) }
            }
            .disabled(shell.thread == nil)
            .accessibilityIdentifier("open-current-thread-in-window")
            Button("Agents", systemImage: "circle.hexagongrid.fill") {
                openWindow(id: WindowID.agents, value: AgentsBoard.all)
            }
            Toggle("Dim surroundings", systemImage: "moon.fill", isOn: $dimsSurroundings)
            Menu("More", systemImage: "ellipsis") {
                Button("Reload", systemImage: "arrow.clockwise") { Task { await shell.reload() } }
                    .keyboardShortcut("r", modifiers: .command)
                AppearanceMenuItems()
                Divider()
                Button("Servers", systemImage: "server.rack") { model.isShowingServers = true }
            }
        }
    }
}
