import SwiftUI

/// A thread in a tab, with its bar. The window's one page is behind it while it's
/// the one on show; see `AppPlaces.holder`.
struct ThreadPane<Page: View>: View {
    @Environment(AppModel.self) private var model
    @Environment(AppPlaces.self) private var places
    let shell: WebShell
    let tab: AppTab
    let thread: ThreadReference
    /// Lays out what's below the bar.
    @ViewBuilder let layout: (ThreadScreen) -> Page
    @State private var look = SkyLook()

    var body: some View {
        let cover = look.cover(of: thread, on: model.board)
        let sky = cover.map { SkyColours(hue: $0.hue) }
        layout(
            ThreadScreen(shell: shell, thread: thread, isOnShow: isOnShow, cover: cover, look: look)
        )
        #if targetEnvironment(macCatalyst)
            .modifier(ClearOfInspector())
        #endif
        .colours(of: sky)
        .transaction(value: sky) { if look.fades { $0.animation = .swap } }
        .onChange(of: Beside(isOnShow: isOnShow, sky: sky), initial: true) { _, beside in
            guard beside.isOnShow, shell.sky != beside.sky else { return }
            withAnimation(look.fades ? .swap : nil) { shell.sky = beside.sky }
        }
        .onChange(of: places.pose, initial: true) { shell.isFoldedAcross = places.pose == .across }
        .modifier(
            ThreadBar(
                shell: shell, tab: tab, thread: thread, isOnShow: isOnShow, look: look,
                hasPicture: cover?.own.isEmpty == false)
        )
        .hasOutsideArrow(of: shell, in: sky, isHidden: look.isOpen)
        .onChange(of: thread) { look.isOpen = false }
        .onChange(of: look.isOpen) { _, isOpen in if isOpen { UIApplication.stopWriting() } }
        .task(id: Reading(threadID: thread.threadID, date: turnedAt)) {
            await model.board.covers.read(of: thread.threadID)
            if let summary = model.board.thread(thread.threadID) { await model.board.findPicture(of: summary) }
            // What came with the turn is copied only after it.
            do { try await Task.sleep(for: .seconds(20)) } catch { return }
            await model.board.covers.read(of: thread.threadID)
        }
    }

    /// Its pictures are read as it opens, and once it has answered.
    private struct Reading: Equatable {
        let threadID: String
        let date: Date?
    }

    /// What stands beside the thread is in its colours, too, but not in here.
    private struct Beside: Equatable {
        let isOnShow: Bool
        let sky: SkyColours?
    }

    private var turnedAt: Date? { model.board.thread(thread.threadID)?.attentionAt }

    private var isOnShow: Bool { places.holder == .thread(tab, thread) }
}

extension ThreadPane where Page == ThreadScreen {
    init(shell: WebShell, tab: AppTab, thread: ThreadReference) {
        self.init(shell: shell, tab: tab, thread: thread) { $0 }
    }
}

/// The bar over a thread: its title, which opens its header, and its details.
private struct ThreadBar: ViewModifier {
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(AppModel.self) private var model
    @Environment(AppPlaces.self) private var places
    @Environment(\.barsRunDownSide) private var barsRunDownSide
    let shell: WebShell
    let tab: AppTab
    let thread: ThreadReference
    let isOnShow: Bool
    let look: SkyLook
    let hasPicture: Bool
    #if targetEnvironment(macCatalyst)
        @State private var prompt: ThreadPrompt?
    #endif

    func body(content: Content) -> some View {
        content
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            #if os(iOS) && !targetEnvironment(macCatalyst)
                .modifier(SideTitle { pill })
                // The clock is only as light as the bar's signs over a ground of the bar's.
                .toolbarBackground(.clear, for: .navigationBar)
                .toolbarBackgroundVisibility(
                    hasPicture ? .visible : shell.conversation.current == nil ? .automatic : .hidden,
                    for: .navigationBar)
                // With nil, it would stay as it was before.
                .toolbarColorScheme(
                    isBarOnPicture ? .dark : colorScheme, for: .navigationBar)
                // Below the messages there's the box to write in.
                .toolbarVisibility(
                    places.isStacked || places.hasTalkBelow && !places.showsList ? .hidden : .automatic, for: .tabBar)
            #endif
            #if targetEnvironment(macCatalyst)
                .background { WindowSubtitle(text: shell.subtitle(of: thread)) }
                .toolbarBackgroundVisibility(
                    shell.conversation.current == nil ? .automatic : .hidden, for: .navigationBar)
                .toolbar {
                    ThreadControls(shell: shell, tab: tab)
                    ToolbarItem(placement: .topBarTrailing) {
                        ThreadMenuItem(shell: shell, thread: thread, prompt: $prompt)
                    }
                }
                .modifier(ThreadActionPrompts(prompt: $prompt) { _, _ in places.leave() })
            #else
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
            #endif
            .background { ReloadButton(shell: shell).hidden() }
            .modifier(TakesHeader(shell: shell, isOnShow: isOnShow, takesTitle: true))
            .onChange(of: isOnShow ? isBarOnPicture : nil, initial: true) { _, isOnPicture in
                if let isOnPicture { shell.isBarOnPicture = isOnPicture }
            }
    }

    private var signs: Color { .signs(isOnPicture: isBarOnPicture, in: colorScheme) }

    /// On a phone on its side the open header has its words below the bar's buttons. Those
    /// at the side of an iPhone Duo are beside the messages.
    private var isBarOnPicture: Bool {
        guard hasPicture, !barsRunDownSide else { return false }
        if look.isOpen { return verticalSizeClass != .compact }
        // Printed, it's as light as the thread's paper.
        return model.board.drawing(of: thread.threadID).texture.shown(contrast) != .print
    }

    private var pill: some View {
        TitlePlace(says: places.isStacked || !places.showsList || barsRunDownSide) {
            ThreadTitle(shell: shell, thread: thread, look: look)
                #if os(iOS)
                    // On its own the glass leaves them white in the light after the dark.
                    .foregroundStyle(signs)
                    .padding(.horizontal, 14)
                    .glassEffect(.regular.interactive(), in: .capsule)
                    .environment(\.colorScheme, isBarOnPicture ? .dark : colorScheme)
                #endif
                .inFront(Lift.title)
                // The open header says the same.
                .opacity(look.isOpen ? 0 : 1)
                .allowsHitTesting(!look.isOpen)
                .accessibilityHidden(look.isOpen)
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

extension ThreadBoard {
    func title(of thread: ThreadReference) -> String? { self.thread(thread.threadID)?.title }
}
