import SwiftUI

/// The threads beside the page, with the window's controls in an ornament below.
struct Browser: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow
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
                // The threads are in the window's own list.
                .onChange(of: ObjectIdentifier(shell), initial: true) { shell.take([.list]) }
            }
        }
        .onChange(of: model.requestedPath) { _, path in
            if path != nil { showsInbox = false }
        }
        .onChange(of: model.activeProfileID) { showsInbox = false }
    }

    private var selection: Binding<String?> {
        Binding { showsInbox ? ThreadSidebar.inbox : shell?.thread?.threadID } set: { id in
            guard let id else { return }
            showsInbox = id == ThreadSidebar.inbox
            if !showsInbox { shell?.open(threadID: id) }
        }
    }

    private func open(_ path: String, in shell: WebShell) {
        showsInbox = false
        shell.open(path)
    }

    private var isOverviewOpen: Binding<Bool> {
        Binding { model.isOverviewOpen } set: { isOpen in
            if isOpen {
                openWindow(id: WindowID.overview, value: OverviewKey.only)
            } else {
                dismissWindow(id: WindowID.overview, value: OverviewKey.only)
            }
        }
    }

    @ToolbarContentBuilder
    private func controls(_ shell: WebShell) -> some ToolbarContent {
        ToolbarItemGroup(placement: .bottomOrnament) {
            Button("Back", systemImage: "chevron.backward") { shell.goBack() }
                .disabled(!shell.canGoBack)
                .keyboardShortcut("[", modifiers: .command)
            Button("New thread", systemImage: "square.and.pencil") { open("/", in: shell) }
            .keyboardShortcut("n", modifiers: .command)
            Button("Open in its own window", systemImage: "macwindow.badge.plus") {
                if let thread = shell.thread { openWindow(id: WindowID.thread, value: thread) }
            }
            .disabled(shell.thread == nil)
            .accessibilityIdentifier("open-current-thread-in-window")
            if !showsInbox { ThreadDecisionButton(shell: shell) }
            Toggle(
                model.board.decisions == nil ? "Projects" : "Coordinators",
                systemImage: "square.stack.3d.up.fill", isOn: isOverviewOpen
            )
            .accessibilityIdentifier("overview")
            if shell.places.hasSections, !showsInbox { SectionsButton(shell: shell) }
            Menu("More", systemImage: "ellipsis") {
                PlaceMenuItems(places: shell.places) { open($0, in: shell) }
                Divider()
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
