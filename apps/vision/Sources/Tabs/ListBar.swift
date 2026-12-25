import SwiftUI

/// The title over a tab's list, or in its place what was done, for as long as it
/// can be taken back. Where the list has the tabs, they're instead of the title.
struct ListBar: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(AppPlaces.self) private var places
    @Environment(\.barsRunDownSide) private var barsRunDownSide
    @State private var width = 320.0
    let shell: WebShell
    let tab: AppTab

    func body(content: Content) -> some View {
        let said = barsRunDownSide ? nil : Said(model.board)
        let hasTabs = places.hasTabsInList
        content
            .navigationTitle(said == nil || hasTabs ? tab.title : "")
            #if os(iOS)
                .toolbarTitleDisplayMode(hasTabs ? .inline : .inlineLarge)
            #endif
            .toolbar {
                if hasTabs {
                    ToolbarItem(placement: .principal) { ListTabs(width: width) }
                } else if let said {
                    ToolbarItem(placement: .topBarLeading) { SaidLabel(said: said) }
                }
            }
            .onGeometryChange(for: Double.self) { $0.size.width } action: { width = $0 }
            .overlay(alignment: .bottom) {
                if hasTabs, let said {
                    SaidLabel(said: said, lines: 2).floatingGlass(in: .capsule).padding(12)
                        .transition(.opacity)
                }
            }
            .animation(.default, value: said)
    }
}

/// What a window offers wherever one is in it: the person's own things, talking
/// to bb and a new thread. On Apple Vision Pro they're in an ornament.
struct ListControls: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(AppPlaces.self) private var places
    @Environment(\.barsRunDownSide) private var barsRunDownSide
    let shell: WebShell
    let tab: AppTab

    func body(content: Content) -> some View {
        content
        #if os(iOS)
            .background {
                Color.clear.onGeometryChange(for: Double.self) { $0.frame(in: .global).minY } action: {
                    if tab == places.tab { places.barEnd = $0 }
                }
            }
        #endif
        .toolbar {
            #if os(visionOS)
                RoomControls(shell: shell)
            #else
                if places.hasTabsInList {
                    ToolbarItem(placement: .topBarLeading) { ListToggle() }
                    // The tabs leave no room for it over the list.
                    if tab == .inbox, let origin = places.origin {
                        ToolbarItem(placement: .topBarLeading) { BackToOrigin(thread: origin.thread) }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) { PersonMenu(shell: shell) }
                    .runningDownSide()
                ToolbarSpacer(.fixed, placement: .topBarTrailing)
                PluginToolbarItems(
                    shell: shell, placement: .topBarTrailing, showsOnlyActive: isShort)
                ToolbarItem(placement: .topBarTrailing) { NewThreadButton() }
                    .runningDownSide()
            #endif
        }
    }

    /// What was done needs the room on a phone, for a few seconds.
    private var isShort: Bool {
        places.isStacked && !barsRunDownSide && Said(model.board) != nil
    }
}

struct NewThreadButton: View {
    @Environment(AppPlaces.self) private var places

    var body: some View {
        Button("New thread", systemImage: "square.and.pencil") { places.page = "/" }
            .keyboardShortcut("n", modifiers: .command)
    }
}

/// The person's own things: bb's other pages, its servers and how it looks.
struct PersonMenu: View {
    @Environment(AppModel.self) private var model
    @Environment(AppPlaces.self) private var places
    let shell: WebShell

    var body: some View {
        Menu("Servers and settings", systemImage: "person.crop.circle") {
            PlaceMenuItems(places: shell.places) { places.page = $0 }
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
                ReloadButton(shell: shell)
            }
        }
        .accessibilityIdentifier("person")
    }

    private var server: Binding<String?> {
        Binding { model.activeProfileID } set: { if let id = $0 { model.activate(id) } }
    }
}
