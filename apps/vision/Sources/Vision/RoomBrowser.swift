import SwiftUI

/// The threads beside the page, with the window's controls in an ornament below.
struct Browser: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @SceneStorage("dimsSurroundings") private var dimsSurroundings = false
    @State private var columns = NavigationSplitViewVisibility.all
    /// Whether the inbox has the page's place.
    @State private var showsInbox = false
    let shell: WebShell?

    var body: some View {
        NavigationSplitView(columnVisibility: $columns) {
            ThreadSidebar(selection: selection)
                .navigationTitle(model.activeProfile?.label ?? "bb")
                .navigationSplitViewColumnWidth(min: 320, ideal: 360, max: 460)
        } detail: {
            if let shell {
                Group {
                    if showsInbox {
                        DecisionInboxView { subject in
                            showsInbox = false
                            shell.open(
                                ThreadReference(
                                    profileID: shell.profile.id, threadID: subject.id,
                                    projectID: subject.projectID
                                ).path)
                        }
                    } else {
                        ShellSurface(shell: shell)
                            .toolbarVisibility(.hidden, for: .navigationBar)
                    }
                }
                .toolbar { controls(shell) }
            }
        }
        .onChange(of: model.requestedPath) { _, path in
            if path != nil { showsInbox = false }
        }
        .onChange(of: model.activeProfileID) { showsInbox = false }
        .preferredSurroundingsEffect(dimsSurroundings ? .dark : nil)
    }

    private var selection: Binding<String?> {
        Binding { showsInbox ? ThreadSidebar.inbox : shell?.thread?.threadID } set: { id in
            guard let id else { return }
            showsInbox = id == ThreadSidebar.inbox
            if !showsInbox { shell?.open(threadID: id) }
        }
    }

    @ToolbarContentBuilder
    private func controls(_ shell: WebShell) -> some ToolbarContent {
        ToolbarItemGroup(placement: .bottomOrnament) {
            Button("Back", systemImage: "chevron.backward") { shell.goBack() }
                .disabled(!shell.canGoBack)
                .keyboardShortcut("[", modifiers: .command)
            Button("New thread", systemImage: "square.and.pencil") {
                showsInbox = false
                shell.open("/")
            }
            .keyboardShortcut("n", modifiers: .command)
            Button("Open in its own window", systemImage: "macwindow.badge.plus") {
                if let thread = shell.thread { openWindow(id: WindowID.thread, value: thread) }
            }
            .disabled(shell.thread == nil)
            .accessibilityIdentifier("open-current-thread-in-window")
            if !showsInbox { ThreadDecisionButton(shell: shell) }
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
        PluginToolbarItems(shell: shell, placement: .bottomOrnament)
    }
}
