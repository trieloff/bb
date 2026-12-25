import SwiftUI

/// The four tabs of a window, and the pages that open over them.
struct AppTabs: View {
    @Environment(AppModel.self) private var model
    @Environment(AppPlaces.self) private var places
    @Environment(\.horizontalSizeClass) private var sizeClass
    let shell: WebShell

    var body: some View {
        TabView(selection: Binding { places.tab } set: { places.choose($0) }) {
            Tab(value: AppTab.inbox) {
                InboxTab(shell: shell)
            } label: {
                label(.inbox)
            }
            .badge(model.board.desk.attention?.stops.count ?? 0)
            Tab(value: AppTab.active) {
                ActiveTab(shell: shell)
            } label: {
                label(.active)
            }
            Tab(value: AppTab.coordinators) {
                CoordinatorsTab(shell: shell)
            } label: {
                label(.coordinators)
            }
            Tab(value: AppTab.search, role: .search) {
                SearchTab(shell: shell)
            } label: {
                label(.search)
            }
        }
        .modifier(TalkPlace(shell: shell))
        .modifier(PageSheet(shell: shell))
        .modifier(PageFollower(shell: shell))
        .modifier(SaysAloud())
        .modifier(SearchShortcuts())
        .modifier(InboxPlace(shell: shell))
        .onChange(of: sizeClass, initial: true) {
            places.isStacked = sizeClass == .compact
            // An iPhone Duo keeps the cards, also when it's open.
            places.answersInThreads =
                !places.isStacked && UIDevice.current.userInterfaceIdiom != .phone
            places.hasTabsInList =
                !places.isStacked && UIDevice.current.userInterfaceIdiom == .pad
        }
        // The badge counts whatever tab shows.
        .task { await model.board.watch() }
        .task { await model.board.watchInbox() }
        // The page loads before anyone gets to it.
        .task(id: ObjectIdentifier(shell)) { await shell.startOnce() }
    }

    private func label(_ tab: AppTab) -> some View { Label(tab.title, systemImage: tab.symbol) }
}
