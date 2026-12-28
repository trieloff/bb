import SwiftUI

/// The menu bar of a Mac and of an iPad: for the window in front, what its buttons do.
struct AppCommands: Commands {
    let model: AppModel
    @FocusedValue(AppPlaces.self) private var places

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("New Thread", systemImage: "square.and.pencil") { places?.page = "/" }
                .keyboardShortcut("n", modifiers: .command)
                .disabled(places == nil)
            Button("New Project…", systemImage: "folder.badge.plus") { places?.isAddingProject = true }
                .keyboardShortcut("n", modifiers: [.command, .shift])
                .disabled(places == nil)
        }
        CommandGroup(replacing: .appSettings) {
            Button("Settings…", systemImage: "slider.horizontal.3") { places?.page = "/settings" }
                .keyboardShortcut(",", modifiers: .command)
                .disabled(places == nil)
            Button("Manage Servers…", systemImage: "server.rack") { model.isShowingServers = true }
        }
        CommandGroup(before: .sidebar) {
            ForEach(Array(AppTab.allCases.enumerated()), id: \.element) { place, tab in
                Button(tab.title, systemImage: tab.symbol) { go(to: tab) }
                    .keyboardShortcut(KeyEquivalent(Character("\(place + 1)")), modifiers: .command)
                    .disabled(places == nil)
            }
            Divider()
            Button(places?.showsList == true ? "Hide Sidebar" : "Show Sidebar", systemImage: "sidebar.leading") {
                places?.showsList.toggle()
            }
            .keyboardShortcut("s", modifiers: [.command, .control])
            .disabled(places.map(\.isStacked) ?? true)
            #if !targetEnvironment(macCatalyst)
                Button(
                    places?.showsDetails == true ? "Hide Details" : "Show Details",
                    systemImage: "sidebar.trailing"
                ) {
                    places?.showsDetails.toggle()
                }
                .disabled(places?.thread == nil)
            #endif
            Divider()
        }
    }

    private func go(to tab: AppTab) {
        guard let places else { return }
        if tab == .search {
            places.askForSearch()
        } else {
            places.showsList = true
            places.choose(tab)
        }
    }
}
