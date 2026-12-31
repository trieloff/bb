import SwiftUI

/// The four tabs of a window, and the pages that open over them. On an iPad they're
/// in a sidebar with their lists, so that what's beside it stays where it is while the
/// person goes from one to the next.
struct AppTabs: View {
    @Environment(AppModel.self) private var model
    @Environment(AppPlaces.self) private var places
    @Environment(\.horizontalSizeClass) private var sizeClass
    let shell: WebShell
    @State private var search = SearchState()

    var body: some View {
        Group {
            #if targetEnvironment(macCatalyst)
                MacFrame(shell: shell, search: search)
            #elseif os(iOS)
                if isPad, !isStacked {
                    FloatingFrame(shell: shell) { tabs }
                } else {
                    tabs.modifier(FindsListPlace())
                }
            #else
                tabs
            #endif
        }
        #if os(iOS)
            .modifier(PalettePlace(shell: shell))
            .background { JourneyKeeper(shell: shell, search: search) }
        #endif
        .modifier(PageSheet(shell: shell))
        .modifier(NewProjectPlace(shell: shell))
        .modifier(PageFollower(shell: shell))
        .modifier(SaysAloud())
        .modifier(SearchShortcuts())
        .modifier(InboxPlace(shell: shell))
        .modifier(ListsKeepUp(shell: shell))
        .modifier(ReadsAhead(shell: shell))
        .onChange(of: isStacked, initial: true) {
            // All that's in the window is made anew.
            shell.conversation.current?.keepPlace()
            places.isStacked = isStacked
            if !isPad || isStacked { places.dockSidebars() }
            // An iPhone Duo keeps the cards, also when it's open. A Mac has room for them.
            #if targetEnvironment(macCatalyst)
                places.answersInThreads = false
            #else
                places.answersInThreads =
                    !places.isStacked && UIDevice.current.userInterfaceIdiom != .phone
            #endif
        }
        // The badge counts whatever tab shows.
        .task { await model.board.watch() }
        .task { await model.board.watchInbox() }
        // The page loads before anyone gets to it.
        .task(id: ObjectIdentifier(shell)) { await shell.startOnce() }
        .onChange(of: shell.isSignedIn) { _, isSignedIn in
            guard isSignedIn else { return }
            Task { await shell.signedIn() }
            Task { await model.board.refresh() }
        }
    }

    /// Whether a list and its thread come one after the other.
    private var isStacked: Bool { sizeClass == .compact }

    private var isPad: Bool { UIDevice.current.isRoomy }

    private var tabs: some View {
        TabView(selection: Binding { places.tab } set: { places.choose($0) }) {
            Tab(value: AppTab.inbox) {
                InboxTab(shell: shell)
            } label: {
                label(.inbox)
            }
            .badge(model.board.desk.attention?.stops.count ?? 0)
            Tab(value: AppTab.work) {
                WorkTab(shell: shell)
            } label: {
                label(.work)
            }
            Tab(value: AppTab.projects) {
                ProjectsTab(shell: shell)
            } label: {
                label(.projects)
            }
            .badge(model.board.unreadCoordinators)
            Tab(value: AppTab.search, role: .search) {
                SearchTab(shell: shell, state: search)
            } label: {
                label(.search)
            }
        }
        .modifier(TalkPlace(shell: shell))
    }

    private func label(_ tab: AppTab) -> some View { Label(tab.title, systemImage: tab.symbol) }
}

/// Asks for a new project's folder, and goes on to its first thread.
private struct NewProjectPlace: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(AppPlaces.self) private var places
    @Environment(\.barSpace) private var barSpace
    let shell: WebShell
    @State private var added: String?

    func body(content: Content) -> some View {
        @Bindable var places = places
        content.presentsSheet(isPresented: $places.isAddingProject) {
            if let added { places.begin(in: added, with: shell) }
            added = nil
        } content: {
            if let send = model.board.sending {
                NewProjectSheet(send: send) { project in
                    added = project
                    await model.board.refresh()
                }
                .grownFromBar(places, in: barSpace)
            }
        }
    }
}

/// Has the lists learn what became of the thread in front while it's there, not once
/// the person is back at them.
private struct ListsKeepUp: ViewModifier {
    @Environment(AppModel.self) private var model
    let shell: WebShell

    private struct Standing: Equatable {
        let threadID: String
        let isRunning: Bool
        let readAt: Double?
    }

    func body(content: Content) -> some View {
        content.onChange(of: standing) { _, standing in
            guard let standing else { return }
            Task { await model.board.learn(standing.threadID, readAt: standing.readAt) }
        }
    }

    private var standing: Standing? {
        shell.conversation.current.map {
            Standing(threadID: $0.threadID, isRunning: $0.pending.isRunning, readAt: $0.lastReadAt)
        }
    }
}
