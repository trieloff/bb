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
                .toolbarBackgroundVisibility(
                    shell.conversation.current == nil ? .automatic : .hidden, for: .navigationBar)
                // Below the messages there's the box to write in.
                .toolbarVisibility(
                    places.isStacked || places.hasTabsInList ? .hidden : .automatic, for: .tabBar)
            #endif
            .toolbar {
                if !barsRunDownSide {
                    ToolbarItem(placement: .principal) {
                        TitlePlace(says: places.isStacked || !places.showsList) {
                            ThreadTitle(shell: shell, thread: thread)
                                #if os(iOS)
                                    .padding(.horizontal, 14)
                                    .glassEffect(.regular.interactive(), in: .capsule)
                                #endif
                        }
                        .frame(
                            idealWidth: isLeading ? 2000 : nil, maxWidth: isLeading ? .infinity : nil,
                            alignment: .leading)
                    }
                }
                ThreadControls(shell: shell, tab: tab)
            }
            .background { ReloadButton(shell: shell).hidden() }
            .modifier(TakesHeader(shell: shell, isOnShow: isOnShow))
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
    @Environment(\.barsRunDownSide) private var barsRunDownSide
    let shell: WebShell
    let isOnShow: Bool

    func body(content: Content) -> some View {
        content.onChange(of: parts, initial: true) { _, parts in parts.map(shell.take) }
    }

    /// Beside the camera of an iPhone Duo a title would add a band across the
    /// top, higher than the page's header, so there that keeps the title.
    private var parts: [WebShell.BarPart]? {
        guard isOnShow, let header = shell.toolbar.header else { return nil }
        var parts: [WebShell.BarPart] = [.list]
        if header.panel != nil { parts.append(.panel) }
        if header.hasMenu { parts.append(.menu) }
        if header.isSimple, !barsRunDownSide { parts.append(.header) }
        return parts
    }
}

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
