import SwiftUI

/// What stands beside a thread or over it: its details, and everything it has open
/// there. It fills the room it's given and brings no ground of its own.
struct RightSidebar: View {
    @Environment(AppPlaces.self) private var places
    let shell: WebShell
    let thread: ThreadReference
    /// Where it floats it's only moved out of sight, and stays until it's there.
    @State private var isThere = false
    /// The one it's about. It follows once the thread's messages are on the screen, as making
    /// all of this anew would hold them up.
    @State private var shown: ThreadReference?

    var body: some View {
        let room = shell.side.room(for: thread)
        let shown = shown ?? thread
        ZStack {
            Color.clear
            if isThere || places.showsDetails {
                SideStack(shell: shell, room: shell.side.room(for: shown)) {
                    if !places.hasRoomForDetails { places.showsDetails = false }
                }
                .id(shown.threadID)
                .allowsHitTesting(shown == thread)
                .environment(shell.conversation.current)
                .environment(shell.look)
            }
        }
        .coloursBesideBars(of: shell.sky)
        .task(id: thread) {
            if self.shown != nil { try? await Task.sleep(for: .milliseconds(30)) }
            if !Task.isCancelled { self.shown = thread }
        }
        .task(id: thread.threadID) { await room.load() }
        .onChange(of: places.showsDetails) { _, isShown in
            if !isShown { room.isMaximized = false }
        }
        .task(id: places.showsDetails) {
            if !places.showsDetails { try? await Task.sleep(for: .milliseconds(600)) }
            if !Task.isCancelled { isThere = places.showsDetails }
        }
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
            Group {
                switch room.pane {
                case .details: details
                case .files: SideFilesView(room: room, folder: nil)
                case .web: SideWebPane(room: room)
                }
            }
            .modifier(SideBar(room: room, title: room.pane.title))
            .modifier(PanePlace(room: room))
            .navigationDestination(for: SideRoom.Stop.self) { stop in
                SideStopView(shell: shell, room: room, stop: stop)
            }
        }
        #if os(visionOS)
            // At the end of the bar, but over it: VoiceOver doesn't find what's in there.
            .overlay(alignment: .topTrailing) {
                if MaximizeButton.isOffered(for: room, in: places) {
                    MaximizeButton(room: room).labelStyle(.iconOnly)
                        .buttonBorderShape(.circle).frame(height: 60).padding(16)
                }
            }
        #endif
        .alert("That didn’t work", isPresented: hasFailed, presenting: failure) { _ in
            Button("OK") {}
        } message: {
            Text($0)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("right-sidebar")
    }

    private var details: some View {
        ScrollViewReader { place in
            ScrollView {
                ThreadDetails(shell: shell, room: room, onLeave: onLeave).padding(16)
            }
            .task(id: room.seeksPages) {
                guard room.seeksPages else { return }
                // The facts above them come in first.
                try? await Task.sleep(for: .milliseconds(500))
                withAnimation(.unlessStill(.large)) { place.scrollTo(ThreadDetails.pages, anchor: .top) }
                room.seeksPages = false
            }
        }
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

/// Puts the choice of a pane in the place of a title. A Mac's bar would have it as large as
/// the buttons right above, so there it's in the column, which needs no bar until something
/// is open.
private struct PanePlace: ViewModifier {
    let room: SideRoom

    func body(content: Content) -> some View {
        #if targetEnvironment(macCatalyst)
            content
                .safeAreaBar(edge: .top, spacing: 0) {
                    PanePicker(room: room).padding(.horizontal, 16).padding(.vertical, 8)
                }
                .toolbarVisibility(.hidden, for: .navigationBar)
        #else
            content.toolbar {
                ToolbarItem(placement: .principal) { PanePicker(room: room).frame(maxWidth: 280) }
            }
        #endif
    }
}

/// What the sidebar has side by side.
private struct PanePicker: View {
    @Bindable var room: SideRoom

    var body: some View {
        Picker("Show", selection: $room.pane) {
            ForEach(SideRoom.Pane.allCases) { Text($0.title).tag($0) }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .accessibilityIdentifier("side-panes")
    }
}

/// The bar of each of its parts: where one is, all of the window for what's open, and a way
/// out of what covers the thread.
struct SideBar: ViewModifier {
    @Environment(AppPlaces.self) private var places
    let room: SideRoom
    let title: String

    func body(content: Content) -> some View {
        content
            .tintedByThread()
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            #if os(iOS)
                .containerBackground(.clear, for: .navigation)
            #endif
            .keepsRoomForBar()
            .toolbar {
                if !places.hasRoomForDetails, room.stops.isEmpty {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close", systemImage: "xmark") { places.showsDetails = false }
                    }
                }
                #if os(iOS)
                    if MaximizeButton.isOffered(for: room, in: places) {
                        ToolbarItem(placement: .topBarTrailing) { MaximizeButton(room: room) }
                    }
                #endif
            }
    }
}

/// What the title in the bar opens.
struct SideTitleMenu<Items: View>: ViewModifier {
    let title: String
    @ViewBuilder let items: Items

    func body(content: Content) -> some View {
        #if os(visionOS)
            // The system's own would be over the window, away from the sidebar.
            content.toolbar {
                ToolbarItem(placement: .principal) {
                    HStack(spacing: 0) {
                        Menu {
                            items
                        } label: {
                            HStack(spacing: 6) {
                                Text(title).font(.headline).lineLimit(1)
                                Image(systemName: "chevron.down").font(.caption.bold())
                                    .foregroundStyle(.secondary).accessibilityHidden(true)
                            }
                            .frame(maxWidth: 180, minHeight: 60)
                            .contentShape(.rect)
                        }
                        .menuStyle(.button)
                        .buttonStyle(.plain)
                        .accessibilityLabel(title)
                    }
                }
            }
        #else
            content.toolbarTitleMenu { items }
        #endif
    }
}

/// Gives what's open all of the window, or its side again.
private struct MaximizeButton: View {
    let room: SideRoom

    var body: some View {
        Button(
            room.isMaximized ? "Restore" : "Maximize",
            systemImage: room.isMaximized
                ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right"
        ) {
            withAnimation(.unlessStill(.large)) { room.isMaximized.toggle() }
        }
        .accessibilityIdentifier("side-maximize")
    }

    static func isOffered(for room: SideRoom, in places: AppPlaces) -> Bool {
        #if targetEnvironment(macCatalyst)
            // The person draws the inspector as wide as they like.
            false
        #else
            // A sheet is made as high as the window by its upper edge.
            !room.stops.isEmpty && !places.isStacked
        #endif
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
        case .folder(let path):
            SideFilesView(room: room, folder: path)
                .modifier(SideBar(room: room, title: (path as NSString).lastPathComponent))
        case .order:
            SideOrderView(room: room).modifier(SideBar(room: room, title: "Open"))
        case .more:
            SideWebView(shell: shell, room: room, tab: nil)
                .modifier(SideBar(room: room, title: "Open"))
        case .automations:
            SideAutomationsView(room: room).modifier(SideBar(room: room, title: "Automations"))
        case .automation(let id):
            SideAutomationView(room: room, id: id).modifier(SideBar(room: room, title: "Automation"))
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
            } else {
                ContentUnavailableView("Closed", systemImage: "rectangle.on.rectangle.slash")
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
            SideFileView(shell: shell, room: room, tab: tab, file: file).id(file)
        default:
            SideWebView(shell: shell, room: room, tab: tab).id(tab.id)
                .modifier(SideBar(room: room, title: room.title(of: tab)))
                .modifier(
                    SideTitleMenu(title: room.title(of: tab)) {
                        SideTabMenu(room: room, tab: tab) { EmptyView() }
                    })
        }
    }
}

/// From one tab to the next, and out of it.
struct SideTabMenu<Extra: View>: View {
    @Bindable var room: SideRoom
    let tab: SideTab
    /// What only this one has.
    @ViewBuilder let extra: Extra

    var body: some View {
        if room.tabs.listed.count > 1 {
            Picker("Open", selection: Binding {
                tab.id
            } set: { id in
                room.tabs[id].map(room.open)
            }) {
                ForEach(room.tabs.listed) { tab in
                    Label(room.title(of: tab), systemImage: tab.symbol).tag(tab.id)
                }
            }
            .pickerStyle(.inline)
        }
        extra
        if case .page(_, let url?, _) = tab.content {
            Link(destination: url) { Label("Open in Safari", systemImage: "safari") }
        }
        if tab.canClose {
            Button("Close", systemImage: "xmark") { room.close([tab.id]) }
        }
    }
}

private struct SideWebView: View {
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
        .onAppear { page = shell.side.pages.page(for: tab, in: room) }
    }
}

/// The tabs in their order, to change that or be rid of some.
private struct SideOrderView: View {
    let room: SideRoom
    @State private var mode = EditMode.active
    private var tabs: [SideTab] { room.listed(in: room.pane) }

    var body: some View {
        List {
            ForEach(tabs) { tab in
                HStack(spacing: 12) {
                    Image(systemName: tab.symbol).foregroundStyle(Shade.softWords).frame(width: 22)
                        .accessibilityHidden(true)
                    Text(room.title(of: tab)).lineLimit(1)
                }
                .deleteDisabled(!tab.canClose)
                .listRowBackground(Color.clear)
            }
            .onDelete { places in
                room.close(Set(places.map { tabs[$0].id }))
                if tabs.isEmpty { room.stops = [] }
            }
            .onMove { from, to in
                var ids = tabs.map(\.id)
                ids.move(fromOffsets: from, toOffset: to)
                room.tabs.arrange(ids)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .environment(\.editMode, $mode)
    }
}

/// The tabs of one of the panes.
struct SideTabRows: View {
    let room: SideRoom
    let pane: SideRoom.Pane

    var body: some View {
        let tabs = room.listed(in: pane)
        // The others say it where they have what opens one.
        let isMaking = room.isOpening && pane == .details
        if !tabs.isEmpty || isMaking {
            DetailsGroup(title: "Open", count: tabs.count > 1 ? tabs.count : nil) {
                ForEach(tabs) { tab in
                    SideTabRow(room: room, tab: tab, detail: tab.detail(among: tabs))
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
                if isMaking {
                    DetailsRow(symbol: "ellipsis", title: "Opening", action: nil) { ProgressView() }
                }
            }
        }
    }
}

/// A field in the column, for what isn't in a bar.
struct SideField: View {
    let symbol, prompt: String
    @Binding var text: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).foregroundStyle(Shade.softWords).accessibilityHidden(true)
            TextField(prompt, text: $text)
                .textFieldStyle(.plain)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
        }
        .padding(.horizontal, 12)
        .frame(minHeight: Reach.hand)
        .background(Shade.paper, in: .capsule)
    }
}

/// The web pages that are open, and a field for one more.
private struct SideWebPane: View {
    let room: SideRoom
    @State private var address = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                SideField(symbol: "globe", prompt: "Address", text: $address)
                    .keyboardType(.URL)
                    .submitLabel(.go)
                    .onSubmit(open)
                    .accessibilityIdentifier("side-address")
                SideTabRows(room: room, pane: .web)
            }
            .padding([.horizontal, .bottom], 16)
            // As high as the field in the files.
            .padding(.top, 8)
        }
    }

    private func open() {
        guard !address.isEmpty else { return }
        guard let url = SideTab.address(address) else {
            room.failure = "That’s no web address."
            return
        }
        address = ""
        room.open(.page(url))
    }
}

private struct SideTabRow: View {
    @Environment(\.displayScale) private var displayScale
    let room: SideRoom
    let tab: SideTab
    let detail: String?
    @State private var icon: UIImage?

    private var page: URL? { if case .page(_, let url, _) = tab.content { url } else { nil } }

    var body: some View {
        DetailsRow(
            symbol: tab.symbol, icon: icon, title: room.title(of: tab), detail: detail,
            action: { room.open(tab) }
        ) {
            if tab.canClose {
                Button("Close \(room.title(of: tab))", systemImage: "xmark") {
                    withAnimation(.unlessStill()) { room.close([tab.id]) }
                }
                .labelStyle(.iconOnly)
                .font(.footnote.bold())
                .foregroundStyle(.tertiary)
                .buttonStyle(RoomyButtonStyle(width: Self.side, height: Self.side))
            }
        }
        .task(id: page?.host()) {
            icon = nil
            guard let page else { return }
            let found = await room.icon?(page, 32 * displayScale)
            if !Task.isCancelled { icon = found }
        }
    }

    #if os(visionOS)
        private static let side = 60.0
    #else
        private static let side = Reach.hand
    #endif
}
