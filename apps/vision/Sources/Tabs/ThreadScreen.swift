import SwiftUI

/// A thread: its messages, and below them the box to write in. The app lays out
/// both. bb's page is behind them, for what only it has, and comes to the front
/// where something of it lies over the messages. Those the app couldn't load are
/// for the page to show.
struct ThreadScreen: View {
    @Environment(\.floatingRoom) private var floatingRoom
    @Environment(\.barsRunDownSide) private var barsRunDownSide
    @Environment(AppPlaces.self) private var places
    let shell: WebShell
    let thread: ThreadReference
    /// Whether it's the one in view, which has the page.
    let isOnShow: Bool
    /// Nil for a thread that isn't known yet.
    let cover: Cover?
    let look: SkyLook

    /// How much of the end the box takes, with what's below it.
    @State private var boxRoom = 0.0
    /// Whether the page has something over the bar, and not just while it loads.
    @State private var isBelowPage = false

    var body: some View {
        let conversation = shell.conversation.of(thread)
        ZStack {
            if isOnShow { page(isAlone: conversation == nil).zIndex(needsPage ? 1 : -1) }
            front(conversation).accessibilityHidden(look.isOpen)
            ShotPlace(shell: shell, place: .thread(thread))
                .ignoresSafeArea(.container, edges: floatingRoom == nil ? [] : .horizontal)
                .accessibilityHidden(look.isOpen)
                .zIndex(1.2)
            if let cover {
                ScreenEdge(colours: SkyColours(hue: cover.hue), hasWater: shell.model.board.water(of: [cover.threadId]) != nil)
                    .zIndex(0.4)
            }
            if let cover {
                // A dialog of the page's lies over this as well.
                ThreadSky(shell: shell, thread: thread, cover: cover, look: look)
                    .zIndex(look.isOpen ? 3 : isBelowPage ? 0.5 : 1.5)
            }
            if isOnShow { ToastLayer(notices: shell.notices).inFront(Lift.notice).zIndex(2) }
        }
        .background { ThreadGround(threadID: cover?.threadId) }
        .task(id: shell.coversBar) {
            if shell.coversBar { try? await Task.sleep(for: .seconds(0.6)) }
            if !Task.isCancelled { isBelowPage = shell.coversBar }
        }
        // Another thread may take the place of this one, which stays on show.
        .onChange(of: isOnShow ? thread : nil, initial: true) { _, thread in
            if let thread { shell.conversation.show(thread) }
        }
    }

    // MARK: - bb's page

    private var needsPage: Bool { !shell.covers.isEmpty }

    /// Alone it has the messages, beside the sidebars and above the box. It lies over
    /// something that only fills the screen: if it had a say in how large that is,
    /// its end would move the box, and the box its end, without end.
    private func page(isAlone: Bool) -> some View {
        Color.clear.allowsHitTesting(false).overlay { pageItself(isAlone: isAlone) }
    }

    @ViewBuilder
    private func pageItself(isAlone: Bool) -> some View {
        let shows = needsPage || isAlone && shell.phase == .ready
        let view = ShellWebView(shell: shell)
            .padding(.bottom, isAlone && !needsPage ? boxRoom : 0)
            .padding(.top, isAlone ? SkyBand.strip : 0)
            .padding(.horizontal, isAlone ? floatingRoom?.side ?? 0 : 0)
            .opacity(shows ? 1 : 0)
            .accessibilityHidden(!shows)
            // Even hidden, a test finds it.
            .accessibilityIdentifier(needsPage ? "page-in-front" : "page")
            .modifier(PageServices(shell: shell))
            .inFront(needsPage ? Lift.panel : 0)
        #if os(visionOS)
            view
        #else
            view.ignoresSafeArea(.container, edges: floatingRoom == nil ? .vertical : .all)
                .ignoresSafeArea(.keyboard)
        #endif
    }

    // MARK: - The app's own

    /// The box stays as it is if it turns out that only the page has the messages.
    private func front(_ conversation: Conversation?) -> some View {
        GeometryReader { proxy in
            let column = ThreadColumn(in: proxy.size.width, beside: floatingRoom)
            ZStack {
                if let conversation {
                    // As it opens there may be no room yet, and all would be laid out for that first.
                    if proxy.size.width > 0 {
                        ThreadStage(shell: shell, conversation: conversation, isOnShow: isOnShow, cover: cover)
                    }
                } else {
                    Color.clear.allowsHitTesting(false)
                        .onGeometryChange(for: Double.self) { $0.safeAreaInsets.bottom } action: {
                            boxRoom = $0
                        }
                }
            }
            .safeAreaBar(edge: .bottom, spacing: 0) {
                MessageBox(shell: shell, place: .thread(thread), outside: sendPlace(in: proxy, column))
                    .inFront(Lift.box)
                    .padding(.horizontal, column.inset)
                    .padding(.vertical, 8)
                    .fadesWhatIsBehind()
            }
            .modifier(SuggestionPlace(shell: shell, place: .thread(thread)))
            .modifier(ClosesShots(shell: shell, place: .thread(thread)))
            .environment(\.threadColumn, column)
            .environment(\.threadHeight, proxy.size.height)
            // Another thread or another width is there at once, whatever moves at the same time:
            // in between, every line would break anew with each step.
            .transaction(value: Setting(column: column, thread: thread.threadID, hue: cover?.hue)) {
                $0.animation = nil
            }
            .overlay { if isOnShow { status(conversation) } }
            .onChange(of: proxy.size.height, initial: true) { _, height in
                if isOnShow { shell.room = height }
            }
        }
        .modifier(KeepsPlace(isWide: true))
    }

    /// On a closed iPhone Duo the words need the width, and the arrow has room below the
    /// bar's buttons. Open, those are far from the box.
    private func sendPlace(in proxy: GeometryProxy, _ column: ThreadColumn) -> SendPlace? {
        guard barsRunDownSide, places.isStacked, let bar = BarColumn(insets: proxy.safeAreaInsets)
        else { return nil }
        return SendPlace(edge: bar.edge, distance: column.inset + BarColumn.gap)
    }

    private struct Setting: Equatable {
        let column: ThreadColumn
        let thread: String
        let hue: Int?
    }

    /// Why there are no messages.
    @ViewBuilder
    private func status(_ conversation: Conversation?) -> some View {
        if conversation == nil {
            ShellStatus(shell: shell)
        } else if conversation?.phase == .loading, shell.phase.isStuck {
            ShellStatus(shell: shell).background { ThreadGround() }
        }
    }
}

/// `ThreadEdge` down the thread, from below its picture to the end of the window. It lies over the
/// messages and moves with nothing in the thread. A list beside that isn't part of it.
private struct ScreenEdge: View {
    @Environment(AppPlaces.self) private var places
    @Environment(\.floatingRoom) private var floatingRoom
    @Environment(\.barInsets) private var barInsets
    let colours: SkyColours
    let hasWater: Bool

    var body: some View {
        GeometryReader { proxy in
            let width = width(in: proxy.size.width)
            line(width)
                .padding(.top, top(proxy.safeAreaInsets.top))
                .padding(.leading, start(proxy.safeAreaInsets.leading, width))
                .ignoresSafeArea()
        }
        .allowsHitTesting(false)
    }

    /// The picture covers what of it lies under it, but not where the line stands out.
    private func top(_ inset: Double) -> Double {
        #if os(visionOS)
            SkyBand.end(under: inset, hasWater: hasWater)
        #else
            inset
        #endif
    }

    private func line(_ width: Double) -> some View {
        #if os(visionOS)
            RoundLine(colours: colours, width: width).meetsWindow()
        #else
            EdgeLine(colours: colours, width: width)
        #endif
    }

    /// Cut where it gets to a round corner of the window.
    private struct RoundLine: View {
        @Environment(\.boxCorners) private var corners
        let colours: SkyColours
        let width: Double

        var body: some View { EdgeLine(colours: colours, width: width, corners: corners) }
    }

    /// A list's marks stand beside the words, which begin close to the line on a phone and beside a
    /// sidebar.
    private func width(in room: Double) -> Double {
        let lead = ThreadColumn(in: room, beside: floatingRoom).lead
        return floatingRoom?.isBeside == true || lead < 2 * ThreadColumn.margin - ThreadEdge.width
            ? ThreadEdge.inRows : ThreadEdge.width
    }

    /// - Parameter inset: what the window keeps free there, which may only be for its camera.
    private func start(_ inset: Double, _ width: Double) -> Double {
        #if os(visionOS) || targetEnvironment(macCatalyst)
            inset
        #else
            if let floatingRoom {
                // Between the sidebar and the words, where the numbers of a list may stand.
                let isBesideList = floatingRoom.isBeside && barInsets.leading == floatingRoom.side
                let gap = (FloatingRoom.margin - width) / 2
                return isBesideList ? floatingRoom.side - gap - width : 0
            }
            let isBesideList = !places.isStacked && places.showsList && places.listPlace != .over
            return isBesideList && inset > ListPlace.leastWidth ? inset : 0
        #endif
    }
}

/// The thread's messages, and unseen behind them those of the threads the person was at last or
/// may go to next. Making a screen of messages takes longer than a press may.
struct ThreadStage: View {
    @Environment(AppModel.self) private var model
    let shell: WebShell
    let conversation: Conversation
    let isOnShow: Bool
    let cover: Cover?

    var body: some View {
        let all = isOnShow ? shell.conversation.onStage(with: conversation) : [conversation]
        ZStack {
            ForEach(all, id: \.identity) { one in
                let isShown = one === conversation
                // In its own colours already, or all of it would be drawn anew as it comes.
                OwnMessages(shell: shell, conversation: one, hue: (isShown ? cover : own(one))?.hue)
                    .environment(\.boxDepth, isShown ? 1 : 0)
                    .opacity(isShown ? 1 : 0)
                    .allowsHitTesting(isShown)
                    .accessibilityHidden(!isShown)
                    .zIndex(isShown ? 1 : 0)
            }
        }
    }

    private func own(_ one: Conversation) -> Cover? {
        model.board.cover(
            of: .init(profileID: shell.profile.id, threadID: one.threadID, projectID: one.projectID))
    }
}

/// Nothing in here changes as the thread comes to the front, so none of it is made again.
private struct OwnMessages: View {
    let shell: WebShell
    let conversation: Conversation
    let hue: Int?

    var body: some View {
        ThreadMessages(shell: shell, conversation: conversation)
            .colours(of: hue.map { SkyColours(hue: $0) })
    }
}

extension Conversation {
    nonisolated var identity: ObjectIdentifier { ObjectIdentifier(self) }
}

extension WebShell.Phase {
    /// Whether it won't come by itself.
    var isStuck: Bool {
        switch self {
        case .needsPairing, .failed: true
        case .connecting, .loading, .ready: false
        }
    }
}
