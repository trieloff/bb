import SwiftUI

/// The place of a thread in a tab. The window's one page is in it while it's the
/// one on show; see `AppPlaces.holder`.
struct ThreadPane<Page: View>: View {
    @Environment(AppPlaces.self) private var places
    let shell: WebShell
    let tab: AppTab
    let thread: ThreadReference
    /// Lays out what's below the bar.
    @ViewBuilder let layout: (PageSpot) -> Page

    var body: some View {
        layout(PageSpot(shell: shell, pane: .thread(tab, thread)))
            .onFoldChange { shell.composer.isFoldedAcross = $0?.direction == .across }
            .modifier(ThreadBar(shell: shell, tab: tab, thread: thread, isOnShow: isOnShow))
    }

    private var isOnShow: Bool { places.holder == .thread(tab, thread) }
}

extension ThreadPane where Page == PageSpot {
    init(shell: WebShell, tab: AppTab, thread: ThreadReference) {
        self.init(shell: shell, tab: tab, thread: thread) { $0 }
    }
}

/// Has the window's page, or nothing yet while another place does.
struct PageSpot: View {
    @Environment(AppPlaces.self) private var places
    let shell: WebShell
    let pane: AppPlaces.Pane

    var body: some View {
        if places.holder == pane {
            ShellSurface(shell: shell)
        } else {
            #if os(visionOS)
                Color.clear
            #else
                ShellSurface.backdrop(of: shell).ignoresSafeArea()
            #endif
        }
    }
}

/// The bar over a thread: its title with its menu, and its details.
private struct ThreadBar: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(AppPlaces.self) private var places
    @Environment(\.barsRunDownSide) private var barsRunDownSide
    let shell: WebShell
    let tab: AppTab
    let thread: ThreadReference
    let isOnShow: Bool

    func body(content: Content) -> some View {
        content
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            #if os(iOS)
                .modifier(SideTitle { pill })
                .toolbarBackgroundVisibility(
                    shell.conversation.current == nil ? .automatic : .hidden, for: .navigationBar)
                // Below the messages there's the box to write in.
                .toolbarVisibility(places.isStacked ? .hidden : .automatic, for: .tabBar)
            #endif
            .toolbar {
                if !barsRunDownSide {
                    ToolbarItem(placement: .principal) {
                        pill.frame(
                            idealWidth: isLeading ? 2000 : nil, maxWidth: isLeading ? .infinity : nil,
                            alignment: .leading)
                    }
                }
                ThreadControls(shell: shell, tab: tab)
            }
            .background { ReloadButton(shell: shell).hidden() }
            .modifier(TakesHeader(shell: shell, isOnShow: isOnShow, takesTitle: true))
    }

    private var pill: some View {
        TitlePlace(says: places.isStacked || !places.showsList || barsRunDownSide) {
            ThreadTitle(shell: shell, thread: thread)
                #if os(iOS)
                    .padding(.horizontal, 14)
                    .glassEffect(.regular.interactive(), in: .capsule)
                #endif
        }
    }

    /// The bar goes over the details as well. In its middle, the title would be
    /// over neither.
    private var isLeading: Bool {
        #if os(iOS)
            !places.isStacked && places.hasRoomForDetails && places.showsDetails
        #else
            false
        #endif
    }

    private var title: String {
        barsRunDownSide ? "" : model.board.title(of: thread) ?? shell.toolbar.header?.title ?? ""
    }
}

/// Has the page leave out of its header what the bar shows.
struct TakesHeader: ViewModifier {
    let shell: WebShell
    let isOnShow: Bool
    let takesTitle: Bool

    func body(content: Content) -> some View {
        content.onChange(of: parts, initial: true) { _, parts in parts.map(shell.take) }
    }

    private var parts: [WebShell.BarPart]? {
        guard isOnShow, let header = shell.toolbar.header else { return nil }
        var parts: [WebShell.BarPart] = [.list]
        if header.panel != nil { parts.append(.panel) }
        if header.hasMenu { parts.append(.menu) }
        if header.isSimple, takesTitle { parts.append(.header) }
        return parts
    }
}

#if os(iOS)
    /// The title over the messages where the system's bars run down the side, beside
    /// the camera of an iPhone Duo, and have none.
    private struct SideTitle<Title: View>: ViewModifier {
        @Environment(AppPlaces.self) private var places
        @Environment(\.barsRunDownSide) private var barsRunDownSide
        @ViewBuilder let title: Title
        @State private var height = 80.0

        func body(content: Content) -> some View {
            content
                .environment(\.titleHeight, height)
                .safeAreaBar(edge: .top, spacing: 0) {
                    if barsRunDownSide {
                        title
                            .frame(minHeight: Self.side)
                            // At the height of the list's title and of the button for it.
                            .padding(.top, places.isStacked ? 8 : 24)
                            .padding(.bottom, 8)
                            .padding(.horizontal, places.isStacked ? 16 : Self.side + 28)
                            .frame(maxWidth: .infinity)
                            .onGeometryChange(for: Double.self) { $0.size.height } action: { height = $0 }
                    }
                }
                // The system still keeps room for a bar at the top at times.
                .ignoresSafeArea(.container, edges: barsRunDownSide ? .top : [])
        }

        private static var side: Double { 48 }
    }
#endif

/// The thread's name and project, which open its menu.
struct ThreadTitle: View {
    @Environment(AppModel.self) private var model
    let shell: WebShell
    let thread: ThreadReference

    var body: some View {
        let summary = model.board.thread(thread.threadID)
        let title = model.board.title(of: thread) ?? shell.toolbar.header?.title ?? ""
        ThreadMenuButton(shell: shell) {
            HStack(spacing: 6) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(title).font(.headline).lineLimit(1)
                    if let project = summary?.projectName, !project.isEmpty {
                        Text(project).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                Image(systemName: "chevron.down")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityValue(summary?.projectName ?? "")
        .accessibilityHint("Shows what can be done with the thread")
    }
}

extension ThreadBoard {
    func title(of thread: ThreadReference) -> String? { self.thread(thread.threadID)?.title }
}
