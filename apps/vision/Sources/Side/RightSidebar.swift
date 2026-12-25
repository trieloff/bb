import SwiftUI

/// What stands beside a thread or over it: its details, and everything it has open
/// there. It fills the room it's given and brings no ground of its own.
struct RightSidebar: View {
    @Environment(AppPlaces.self) private var places
    let shell: WebShell
    let thread: ThreadReference

    var body: some View {
        let room = shell.side.room(for: thread)
        SideStack(shell: shell, room: room) {
            if !places.hasRoomForDetails { places.showsDetails = false }
        }
        .id(thread.threadID)
        .environment(shell.conversation.current)
        .environment(shell.look)
        .task(id: thread.threadID) { await room.load() }
    }
}

private struct SideStack: View {
    @Environment(AppPlaces.self) private var places
    let shell: WebShell
    @Bindable var room: SideRoom
    /// Something in it led elsewhere, and what covers the thread may go.
    let onLeave: () -> Void

    var body: some View {
        NavigationStack(path: $room.stops) {
            ScrollView { ThreadDetails(shell: shell, room: room, onLeave: onLeave).padding(16) }
                .modifier(SideBar(room: room, title: "Details"))
                .navigationDestination(for: SideRoom.Stop.self) { stop in
                    SideStopView(shell: shell, room: room, stop: stop)
                }
        }
        .alert("That didn’t work", isPresented: hasFailed, presenting: failure) { _ in
            Button("OK") {}
        } message: {
            Text($0)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("right-sidebar")
    }

    private var failure: String? { room.failure ?? room.tabs.failure }

    private var hasFailed: Binding<Bool> {
        Binding {
            failure != nil
        } set: { _ in
            room.failure = nil
            room.tabs.failure = nil
        }
    }
}

/// The bar of each of its parts: where one is, what can be opened, and a way out of
/// what covers the thread.
struct SideBar<Extra: View>: ViewModifier {
    @Environment(AppPlaces.self) private var places
    let room: SideRoom
    let title: String
    /// What only this part has.
    @ViewBuilder let extra: Extra

    func body(content: Content) -> some View {
        content
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            #if os(iOS)
                .containerBackground(.clear, for: .navigation)
            #endif
            .toolbar {
                if !places.hasRoomForDetails, room.stops.isEmpty {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close", systemImage: "xmark") { places.showsDetails = false }
                    }
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    extra
                    SidePlus(room: room)
                }
            }
    }
}

extension SideBar where Extra == EmptyView {
    init(room: SideRoom, title: String) { self.init(room: room, title: title) { EmptyView() } }
}

/// What can be opened.
private struct SidePlus: View {
    let room: SideRoom

    var body: some View {
        Menu {
            Button("Terminal", systemImage: "apple.terminal") { room.open(.terminal) }
            if room.plugins["side-chat"] != nil {
                Button("Side chat", systemImage: "bubble.left.and.text.bubble.right") {
                    room.open(.sideChat(about: nil))
                }
            }
            Button("Files", systemImage: "folder") { room.open(.files) }
            Divider()
            Button("Info", systemImage: "info.circle") { room.open(.info) }
            Button("More…", systemImage: "square.grid.2x2") { room.open(.more) }
        } label: {
            if room.isOpening {
                ProgressView()
            } else {
                Label("Open", systemImage: "plus")
            }
        }
        .disabled(room.isOpening)
        .accessibilityIdentifier("side-open")
    }
}

/// One of its parts below the details.
private struct SideStopView: View {
    let shell: WebShell
    let room: SideRoom
    let stop: SideRoom.Stop

    var body: some View {
        switch stop {
        case .changes:
            SideChangesView(room: room).modifier(SideBar(room: room, title: "Changes"))
        case .change(let id):
            SideChangeView(room: room, id: id)
        case .files(let folder):
            SideFilesView(room: room, folder: folder)
        case .order:
            SideOrderView(room: room).modifier(SideBar(room: room, title: "Open"))
        case .more:
            SideWebView(shell: shell, room: room, tab: nil)
                .modifier(SideBar(room: room, title: "Open"))
        case .tab(let id):
            SideTabView(shell: shell, room: room, id: id)
        }
    }
}

/// A tab of the thread's, by the app or as a web page.
private struct SideTabView: View {
    let shell: WebShell
    let room: SideRoom
    let id: SideTab.ID

    var body: some View {
        Group {
            if let tab = room.current, tab.id == id {
                content(of: tab)
                    .toolbarTitleMenu { SideTabMenu(room: room, tab: tab) }
            } else {
                ContentUnavailableView("It isn’t open any more", systemImage: "rectangle.on.rectangle.slash")
                    .modifier(SideBar(room: room, title: ""))
            }
        }
        // Closed in another window.
        .onChange(of: room.tabs[id] == nil) { before, isGone in
            if isGone, !before, room.stops.first == .tab(id) { room.stops = [] }
        }
    }

    @ViewBuilder
    private func content(of tab: SideTab) -> some View {
        switch tab.content {
        case .file(let file):
            SideFileView(shell: shell, room: room, file: file).id(file)
        default:
            SideWebView(shell: shell, room: room, tab: tab).id(tab.id)
                .modifier(SideBar(room: room, title: room.title(of: tab)))
        }
    }
}

/// From one tab to the next, and out of it.
private struct SideTabMenu: View {
    @Bindable var room: SideRoom
    let tab: SideTab

    var body: some View {
        if room.tabs.listed.count > 1 {
            Picker("Open", selection: Binding {
                tab.id
            } set: {
                room.stops = [.tab($0)]
            }) {
                ForEach(room.tabs.listed) { tab in
                    Label(room.title(of: tab), systemImage: tab.symbol).tag(tab.id)
                }
            }
            .pickerStyle(.inline)
        }
        if case .page(_, let url?, _) = tab.content {
            Link(destination: url) { Label("Open in Safari", systemImage: "safari") }
        }
        if tab.canClose {
            Button("Close", systemImage: "xmark") { room.close([tab.id]) }
        }
    }
}

private struct SideWebView: View {
    @Environment(AppPlaces.self) private var places
    let shell: WebShell
    let room: SideRoom
    let tab: SideTab?
    @State private var page: SidePage?

    var body: some View {
        Group {
            if let page {
                SidePageView(page: page) { shell.side.pages.hide(page) }
            } else {
                Color.clear
            }
        }
        // A sidebar that floats is only out of sight when it's closed.
        .onChange(of: places.showsDetails, initial: true) { _, isShown in
            page = isShown ? shell.side.pages.page(for: tab, in: room) : nil
        }
    }
}

/// The tabs in their order, to change that or be rid of some.
private struct SideOrderView: View {
    let room: SideRoom
    @State private var mode = EditMode.active

    var body: some View {
        List {
            ForEach(room.tabs.listed) { tab in
                HStack(spacing: 12) {
                    Image(systemName: tab.symbol).foregroundStyle(Shade.softWords).frame(width: 22)
                        .accessibilityHidden(true)
                    Text(room.title(of: tab)).lineLimit(1)
                }
                .deleteDisabled(!tab.canClose)
                .listRowBackground(Color.clear)
            }
            .onDelete { places in
                room.close(Set(places.map { room.tabs.listed[$0].id }))
                if room.tabs.listed.isEmpty { room.stops = [] }
            }
            .onMove { from, to in
                var ids = room.tabs.listed.map(\.id)
                ids.move(fromOffsets: from, toOffset: to)
                room.tabs.arrange(ids)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .environment(\.editMode, $mode)
    }
}

/// The tabs in the details.
struct SideTabRows: View {
    let room: SideRoom

    var body: some View {
        let tabs = room.tabs.listed
        if !tabs.isEmpty {
            DetailsGroup(title: "Open", count: tabs.count > 1 ? tabs.count : nil) {
                ForEach(tabs) { tab in
                    DetailsRow(
                        symbol: tab.symbol, title: room.title(of: tab), detail: tab.detail,
                        action: { room.open(tab) }
                    ) {
                        if tab.canClose {
                            Button("Close \(room.title(of: tab))", systemImage: "xmark") {
                                withAnimation { room.close([tab.id]) }
                            }
                            .labelStyle(.iconOnly)
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.tertiary)
                            .buttonStyle(RoomyButtonStyle(width: Self.side, height: Self.side))
                        }
                    }
                    .contextMenu {
                        if tabs.count > 1 {
                            Button("Reorder", systemImage: "arrow.up.arrow.down") {
                                room.stops = [.order]
                            }
                        }
                        if tab.canClose {
                            Button("Close", systemImage: "xmark") { room.close([tab.id]) }
                        }
                    }
                }
            }
        }
    }

    #if os(visionOS)
        private static let side = 60.0
    #else
        private static let side = 44.0
    #endif
}
