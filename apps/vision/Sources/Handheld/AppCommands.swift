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
            Button("Servers…", systemImage: "server.rack") { model.isShowingServers = true }
        }
        #if targetEnvironment(macCatalyst)
            CommandGroup(before: .sidebar) { sights }
        #else
            // The iPad has "Show Sidebar" there with the same keys, which does nothing for lists
            // like these, and leaves ours out.
            CommandGroup(replacing: .sidebar) { sights }
        #endif
        CommandMenu("Go") {
            Button("Back", systemImage: "chevron.backward") { places?.go(.back) }
                .keyboardShortcut("[", modifiers: .command)
                .disabled(places.map { $0.ways(.back).isEmpty && $0.page == nil } ?? true)
            Button("Forward", systemImage: "chevron.forward") { places?.go(.forward) }
                .keyboardShortcut("]", modifiers: .command)
                .disabled(places?.ways(.forward).isEmpty ?? true)
            #if targetEnvironment(macCatalyst)
                Divider()
                ways("Back To", .back)
                ways("Forward To", .forward)
            #endif
            if UIDevice.current.isRoomy {
                Divider()
                Button("Open Quickly…", systemImage: "magnifyingglass") { openPalette() }
                    .keyboardShortcut("k", modifiers: .command)
                    .disabled(places == nil)
            }
        }
    }

    @ViewBuilder
    private var sights: some View {
        ForEach(Array(AppTab.allCases.enumerated()), id: \.element) { place, tab in
            Button(tab.title, systemImage: tab.symbol) { places?.visit(tab) }
                .keyboardShortcut(KeyEquivalent(Character("\(place + 1)")), modifiers: .command)
                .disabled(places == nil)
        }
        Divider()
        Button(places?.showsList == true ? "Hide Sidebar" : "Show Sidebar", systemImage: "sidebar.leading") {
            places?.toggle(\.showsList)
        }
        .keyboardShortcut("s", modifiers: [.command, .control])
        .disabled(places.map(\.isStacked) ?? true)
        #if !targetEnvironment(macCatalyst)
            Button(
                places?.showsDetails == true ? "Hide Details" : "Show Details",
                systemImage: "sidebar.trailing"
            ) {
                places?.toggle(\.showsDetails)
            }
            .disabled(places?.thread == nil)
        #endif
        Divider()
    }

    #if targetEnvironment(macCatalyst)
        /// What holding a button lists elsewhere.
        private func ways(_ title: String, _ turn: AppPlaces.Turn) -> some View {
            Menu(title) {
                if let places { JourneyWays(model: model, places: places, turn: turn) }
            }
            .disabled(places?.ways(turn).isEmpty ?? true)
        }
    #endif

    /// Only opens it, as the system repeats a key that's held, or let go of while the app is busy.
    /// `PaletteField` closes it.
    private func openPalette() {
        // These lie over the window, and would lie over the palette.
        guard let places, !model.isShowingServers, !model.isShowingOpenSource, !places.isAddingProject
        else { return }
        places.showsPalette = true
    }
}
