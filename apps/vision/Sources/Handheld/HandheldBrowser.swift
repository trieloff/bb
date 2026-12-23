import SwiftUI

/// The threads and the page on iPhone and iPad: one after the other where
/// there's room for one, side by side otherwise. An iPhone Duo is both, and
/// keeps its place as it opens and closes.
struct Browser: View {
    @Environment(AppModel.self) private var model
    @Environment(\.horizontalSizeClass) private var sizeClass
    let shell: WebShell?
    @State private var columns = NavigationSplitViewVisibility.all
    @State private var compactColumn = NavigationSplitViewColumn.sidebar
    @State private var fold: Fold?
    /// The columns to bring back once the device is flat again.
    @State private var flatColumns: NavigationSplitViewVisibility?
    /// Whether the inbox has the page's place, and the page opens from there.
    @State private var showsInbox = false
    @State private var opened: [ThreadReference] = []
    /// While the page goes back to the inbox.
    @State private var isReturning = false

    var body: some View {
        NavigationSplitView(columnVisibility: $columns, preferredCompactColumn: column) {
            ThreadSidebar(selection: selection)
                .navigationTitle(model.activeProfile?.label ?? "bb")
                .modifier(ListControls(shell: shell, onOpen: open, onCompose: composeFromList))
                // The threads are in view already, on the flat half.
                .toolbar(removing: fold?.direction == .across ? .sidebarToggle : nil)
        } detail: {
            if let shell {
                if showsInbox {
                    NavigationStack(path: inboxPath) {
                        inbox(shell)
                            .navigationDestination(for: ThreadReference.self) { _ in page(shell) }
                    }
                } else {
                    page(shell)
                }
            }
        }
        .navigationSplitViewStyle(.balanced)
        .preferredColorScheme(shell?.theme)
        .onFoldChange { fold = $0 }
        .onChange(of: fold?.direction) { _, direction in arrange(for: direction) }
        .onChange(of: shell.map(ObjectIdentifier.init), initial: true) {
            if shell?.thread != nil { compactColumn = .detail }
            shell?.onToggleList = toggleList
        }
        // The page loads before anyone gets to it.
        .task(id: shell.map(ObjectIdentifier.init)) { await shell?.startOnce() }
        .onChange(of: model.requestedPath) { _, path in
            guard let path else { return }
            showsInbox = false
            if path != "/" { compactColumn = .detail }
        }
        .onChange(of: model.activeProfileID) { showsInbox = false }
    }

    private var isCompact: Bool { sizeClass == .compact }

    /// With one column, the system takes going back from the page to the inbox
    /// for going back to the threads as well.
    private var column: Binding<NavigationSplitViewColumn> {
        Binding { compactColumn } set: { next in
            if next == .sidebar, showsInbox, isReturning || !opened.isEmpty { return }
            compactColumn = next
        }
    }

    private var inboxPath: Binding<[ThreadReference]> {
        Binding { opened } set: { next in
            if next.count < opened.count {
                isReturning = true
                Task { isReturning = false }
            }
            opened = next
        }
    }

    private func page(_ shell: WebShell) -> some View {
        PagePane(shell: shell, selection: selection, isCompact: isCompact, onCompose: compose)
    }

    private func inbox(_ shell: WebShell) -> some View {
        DeskLayout {
            DecisionInboxView { subject in
                let thread = ThreadReference(
                    profileID: shell.profile.id, threadID: subject.id, projectID: subject.projectID)
                shell.open(thread.path)
                opened = [thread]
            }
        } desk: {
            ThreadSidebar(selection: selection, isDesk: true)
        }
        .navigationBarTitleDisplayMode(.inline)
    }

    /// With one column, nothing is selected while the list shows, so tapping
    /// the thread left a moment ago goes back to it.
    private var selection: Binding<String?> {
        Binding {
            if isCompact, compactColumn == .sidebar { return nil }
            return showsInbox ? ThreadSidebar.inbox : shell?.thread?.threadID
        } set: { id in
            guard let id else { return }
            opened = []
            showsInbox = id == ThreadSidebar.inbox
            if !showsInbox { shell?.open(threadID: id) }
            compactColumn = .detail
        }
    }

    private var composeFromList: (() -> Void)? {
        isCompact ? { compose() } : nil
    }

    private func compose() { open("/") }

    private func open(_ path: String) {
        opened = []
        showsInbox = false
        shell?.open(path)
        compactColumn = .detail
    }

    private func toggleList() {
        withAnimation {
            if isCompact {
                compactColumn = .sidebar
            } else {
                columns = columns == .detailOnly ? .all : .detailOnly
            }
        }
    }

    /// A fold down the middle suits a list on one side and the page on the
    /// other. One across puts the threads on the flat half; see PagePane.
    private func arrange(for direction: Fold.Direction?) {
        withAnimation {
            if direction == nil {
                if let flatColumns { columns = flatColumns }
                flatColumns = nil
            } else {
                if flatColumns == nil { flatColumns = columns }
                columns = direction == .upright ? .all : .detailOnly
            }
        }
    }
}

/// The list's own controls.
private struct ListControls: ViewModifier {
    @Environment(AppModel.self) private var model
    let shell: WebShell?
    let onOpen: (String) -> Void
    /// Nil where the page, and its button for this, is in view too.
    let onCompose: (() -> Void)?

    func body(content: Content) -> some View {
        content.toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu("More", systemImage: "ellipsis") {
                    if let shell { PlaceMenuItems(places: shell.places, open: onOpen) }
                    Section {
                        if model.profiles.count > 1 {
                            Picker("Server", systemImage: "server.rack", selection: server) {
                                ForEach(model.profiles) { Text($0.label).tag(Optional($0.id)) }
                            }
                            .pickerStyle(.menu)
                        }
                        Button("Manage servers…", systemImage: "slider.horizontal.3") {
                            model.isShowingServers = true
                        }
                    }
                    Section {
                        AppearanceMenuItems()
                        if let shell { ReloadButton(shell: shell) }
                    }
                }
            }
            DefaultToolbarItem(kind: .search, placement: .bottomBar)
            if let onCompose {
                ToolbarSpacer(.fixed, placement: .bottomBar)
                ToolbarItem(placement: .bottomBar) { ComposeButton(action: onCompose) }
            }
        }
    }

    private var server: Binding<String?> {
        Binding { model.activeProfileID } set: { if let id = $0 { model.activate(id) } }
    }
}

struct ComposeButton: View {
    let action: () -> Void

    var body: some View {
        Button("New thread", systemImage: "square.and.pencil", action: action)
            .keyboardShortcut("n", modifiers: .command)
    }
}
