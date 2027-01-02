import SwiftUI

/// The title over a tab's list, or in its place what was done, for as long as it
/// can be taken back.
struct ListBar: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(AppPlaces.self) private var places
    @Environment(\.barsRunDownSide) private var barsRunDownSide
    let shell: WebShell
    let tab: AppTab

    func body(content: Content) -> some View {
        let said = barsRunDownSide ? nil : Said(model.board)
        content
            .navigationTitle(said != nil ? "" : makesWay ? Self.blank : hasOwnTitle ? "" : tab.title)
            #if os(iOS)
                .toolbarTitleDisplayMode(.inlineLarge)
            #endif
            .keepsRoomForBar()
            .toolbar {
                if let said {
                    ToolbarItem(placement: .topBarLeading) { SaidLabel(said: said) }
                }
                #if os(iOS)
                    if said == nil, !makesWay, hasOwnTitle {
                        ToolbarItem(placement: .topBarLeading) {
                            Text(tab.title)
                                .font(.largeTitle.bold())
                                .lineLimit(1)
                                .fixedSize()
                                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                                .foregroundStyle(Shade.words)
                                .accessibilityShowsLargeContentViewer()
                                .accessibilityAddTraits(.isHeader)
                                .accessibilityIdentifier("list-title")
                        }
                        .sharedBackgroundVisibility(.hidden)
                    }
                #endif
                #if os(visionOS)
                    // The ornament has the rest.
                    if tab == .projects {
                        ToolbarItem(placement: .topBarTrailing) { NewButton(shell: shell, tab: tab) }
                    }
                #endif
            }
    }

    /// With a field right below the bar, the system leaves its own out.
    private var hasOwnTitle: Bool {
        #if os(iOS)
            tab == .search && !places.isStacked
        #else
            false
        #endif
    }

    /// Whether `SaidOverlay` has the title's place.
    private var makesWay: Bool {
        barsRunDownSide && !places.isOnShow(in: places.tab) && Said(model.board) != nil
    }

    /// Keeps the title's room, which the list would move into.
    private static let blank = "\u{00A0}"
}

/// What a window offers wherever one is in it: the person's own things, talking
/// to bb and a new thread. On Apple Vision Pro they're in an ornament.
struct ListControls: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(AppPlaces.self) private var places
    @Environment(\.barsRunDownSide) private var barsRunDownSide
    @Environment(\.barSpace) private var barSpace
    let shell: WebShell
    let tab: AppTab

    func body(content: Content) -> some View {
        content
            .showsOnlyBarButtons()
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
                ToolbarItem(placement: .topBarTrailing) {
                    SettingsMenu(shell: shell).signInBar(isOnPicture: isOnPicture)
                }
                .isSpot(.settings, in: tab, barSpace)
                .runningDownSide()
                ToolbarSpacer(.fixed, placement: .topBarTrailing)
                PluginToolbarItems(
                    shell: shell, placement: .topBarTrailing, showsOnlyActive: isShort,
                    isOnPicture: isOnPicture)
                ToolbarItem(placement: .topBarTrailing) {
                    NewButton(shell: shell, tab: tab).signInBar(isOnPicture: isOnPicture)
                }
                .isSpot(.new, in: tab, barSpace)
                .runningDownSide()
            #endif
        }
    }

    /// Where there's room for one, the thread comes with a bar of its own.
    private var isOnPicture: () -> Bool {
        { [places, shell] in !places.isStacked && places.thread != nil && shell.isBarOnPicture }
    }

    /// What was done needs the room on a phone, for a few seconds.
    private var isShort: Bool {
        places.isStacked && !barsRunDownSide && Said(model.board) != nil
    }
}

extension Color {
    /// What the signs in a bar have. On its own the system leaves some of them white once
    /// the bar has come off a picture, or the device goes from dark to light.
    static func signs(isOnPicture: Bool, in scheme: ColorScheme) -> Color {
        Shade.words.color(in: isOnPicture ? .dark : scheme)
    }
}

extension View {
    /// Gives a sign in a bar its colour.
    func signInBar(isOnPicture: @escaping () -> Bool) -> some View {
        modifier(SignInBar(isOnPicture: isOnPicture))
    }
}

/// Worked out in the item: a bar isn't always told when only what's in one changes, and a
/// colour from outside would stay as it was.
private struct SignInBar: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    let isOnPicture: () -> Bool

    func body(content: Content) -> some View {
        content.tint(.signs(isOnPicture: isOnPicture(), in: colorScheme))
    }
}

/// Adds to what the tab lists as long as the list is there: a project, or else a
/// thread.
struct NewButton: View {
    @Environment(AppPlaces.self) private var places
    let shell: WebShell
    let tab: AppTab

    var body: some View {
        if tab == .projects, places.isStacked || places.showsList {
            Button("New project", systemImage: "plus") {
                places.press(.new)
                places.isAddingProject = true
            }
        } else {
            NewThreadButton(shell: shell)
        }
    }
}

struct NewThreadButton: View {
    @Environment(AppPlaces.self) private var places
    let shell: WebShell

    var body: some View {
        Button("New thread", systemImage: "square.and.pencil") {
            places.press(.new)
            places.beginThread(with: shell)
        }
            .keyboardShortcut("n", modifiers: .command)
    }
}

extension AppPlaces {
    /// Where a thread has the window to itself, the next one is for its project.
    func beginThread(with shell: WebShell) {
        if !isStacked, !showsList, let thread,
            let project = thread.projectID ?? shell.model.board.thread(thread.threadID)?.projectID
        {
            begin(in: project, with: shell)
        } else {
            page = "/"
        }
    }
}

/// The person's own things: bb's other pages, its servers and how it looks.
struct SettingsMenu: View {
    @Environment(AppModel.self) private var model
    @Environment(AppPlaces.self) private var places
    let shell: WebShell
    @AppStorage("coordinatorOrder") private var order = CoordinatorOrder.hardest

    var body: some View {
        Menu("Servers and settings", systemImage: "slider.horizontal.3") {
            if places.tab == .projects, model.board.decisions?.coordinators.isEmpty == false {
                Section {
                    Picker("Sort", systemImage: "arrow.up.arrow.down", selection: $order) {
                        ForEach(CoordinatorOrder.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.menu)
                }
            }
            PlaceMenuItems(places: shell.places) {
                places.press(.settings)
                places.page = $0
            }
            Section {
                if model.profiles.count > 1 {
                    Picker("Server", systemImage: "server.rack", selection: server) {
                        ForEach(model.profiles) { Text($0.label).tag(Optional($0.id)) }
                    }
                    .pickerStyle(.menu)
                }
                Button("Servers…", systemImage: "externaldrive.connected.to.line.below") {
                    places.press(.settings)
                    model.isShowingServers = true
                }
                Button("Key for links…", systemImage: "key") {
                    places.press(.settings)
                    model.isShowingLinkKey = true
                }
            }
            Section {
                #if os(visionOS)
                    GlassToggle()
                    EyeToggle()
                #elseif !targetEnvironment(macCatalyst)
                    LiveActivityToggle()
                #endif
                ReloadButton(shell: shell)
            }
            Section {
                Button("Open source", systemImage: "text.document") {
                    places.press(.settings)
                    model.isShowingOpenSource = true
                }
            }
        }
        .accessibilityIdentifier("settings")
    }

    private var server: Binding<String?> {
        Binding { model.activeProfileID } set: { if let id = $0 { model.activate(id) } }
    }
}
