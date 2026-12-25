import SwiftUI

/// What waits for the person, one card after the other. In a wide window all of
/// it is listed at the side, and the card's thread is next to it.
struct InboxTab: View {
    @Environment(AppModel.self) private var model
    @Environment(AppPlaces.self) private var places
    let shell: WebShell
    @State private var focus = InboxFocus()
    /// What someone came here for last, so that going on isn't undone.
    @State private var asked: String?

    private var board: ThreadBoard { model.board }
    private var first: String? { places.inboxFirst?.threadID }

    var body: some View {
        TabFrame(shell: shell, tab: .inbox, front: front) { isDesk in
            items(isDesk)
                .toolbar {
                    if let origin = places.origin {
                        ToolbarItem(placement: .topBarLeading) { BackToOrigin(thread: origin.thread) }
                    }
                }
        }
        .modifier(InboxSheets(focus: focus, open: open))
        .modifier(InboxKeys(focus: focus))
        .onChange(of: board.desk.attention, initial: true) {
            focus.follow(board.desk.attention, first: first)
            showAsked()
        }
        .onChange(of: first, initial: true) {
            focus.follow(board.desk.attention, first: first)
            showAsked()
        }
        .onChange(of: places.inboxEntry) { showAsked() }
        .onChange(of: beside, initial: true) { _, thread in places.beside = thread }
    }

    @ViewBuilder
    private func items(_ isDesk: Bool) -> some View {
        if places.isStacked {
            InboxPage(focus: focus, hasPile: true, open: open)
        } else if isDesk {
            InboxPage(focus: focus, part: .answers, open: open)
                .onAppear { focus.isOnDesk = true }
                .onDisappear { focus.isOnDesk = false }
        } else {
            PileList(focus: focus, open: open)
        }
    }

    private var front: some View {
        InboxColumns(shell: shell) {
            InboxPage(
                focus: focus, part: focus.isOnDesk ? .card : .all, hasPile: !places.showsList,
                open: open)
        } openThread: {
            if let entry = focus.shown?.entries.first { open(entry) }
        }
        #if os(iOS)
            // Also behind the bar, which is white of its own.
            .containerBackground(Shade.ground, for: .navigation)
        #endif
    }

    /// The thread of the card in front.
    private var beside: ThreadReference? { focus.shown?.entries.first.flatMap(thread) }

    private func thread(of entry: Attention.Entry) -> ThreadReference? {
        model.activeProfileID.map {
            ThreadReference(profileID: $0, threadID: entry.threadID, projectID: entry.projectID)
        }
    }

    private func open(_ entry: Attention.Entry) {
        if let thread = thread(of: entry) { places.open(thread) }
    }

    /// Goes to what someone came here for, once it's there.
    private func showAsked() {
        guard let thread = first, asked != thread + (places.inboxEntry ?? "") else { return }
        guard board.desk.attention != nil else { return }
        asked = thread + (places.inboxEntry ?? "")
        focus.reveal(places.inboxEntry, of: thread)
    }
}

/// What the Inbox shows over itself.
private struct InboxSheets: ViewModifier {
    @Environment(AppModel.self) private var model
    @Bindable var focus: InboxFocus
    let open: (Attention.Entry) -> Void

    func body(content: Content) -> some View {
        content
            .sheet(item: $focus.sheet) { sheet in
                switch sheet {
                case .pictures(let entry, let index):
                    PicturesSheet(focus: focus, entry: entry, index: index)
                case .plan(let entry): PlanSheet(focus: focus, entry: entry)
                case .secret(let entry): SecretEntrySheet(entry: entry, open: open)
                case .time(let entry): LaterSheet(entry: entry)
                case .command(let entry): CommandSheet(entry: entry)
                }
            }
            .modifier(ThreadActionPrompts(prompt: $focus.prompt) { _, _ in })
            .alert(
                "Clear this card?",
                isPresented: Binding { focus.clearing != nil } set: { if !$0 { focus.clearing = nil } },
                presenting: focus.clearing
            ) { entry in
                Button("Clear", role: .destructive) {
                    Task { await model.board.decide(.clearCard(of: entry.threadID)) }
                }
                Button("Cancel", role: .cancel) {}
            } message: { _ in
                Text("What's still open on it goes unanswered, and the agent isn't told.")
            }
    }
}

/// The arrows go through what waits, and ⌘Z takes the last answer back.
private struct InboxKeys: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(AppPlaces.self) private var places
    /// They have ways of their own to go about, and would find the keys here as
    /// buttons without a picture.
    @Environment(\.accessibilityVoiceOverEnabled) private var hasVoiceOver
    @Environment(\.accessibilitySwitchControlEnabled) private var hasSwitches
    let focus: InboxFocus

    func body(content: Content) -> some View {
        content.background { if !hasVoiceOver, !hasSwitches { keys } }
    }

    private var keys: some View {
        ZStack {
            key("Next card", .downArrow) { focus.move(by: 1) }
            key("Next card", .rightArrow) { focus.move(by: 1) }
            key("Card before", .upArrow) { focus.move(by: -1) }
            key("Card before", .leftArrow) { focus.move(by: -1) }
            Button("Undo") { Task { await model.board.desk.undo() } }
                .keyboardShortcut("z", modifiers: .command)
                .disabled(focus.isWriting || model.board.desk.undoable == nil)
        }
        .disabled(places.tab != .inbox || places.thread != nil || focus.sheet != nil)
        .opacity(0)
        .accessibilityHidden(true)
    }

    private func key(
        _ title: String, _ key: KeyEquivalent, action: @escaping () -> Void
    ) -> some View {
        Button(title, action: action).keyboardShortcut(key, modifiers: []).disabled(focus.isWriting)
    }
}

/// The card and its thread: next to each other, one above the other, or only the
/// card, whatever there's room for.
struct InboxColumns<Card: View>: View {
    @Environment(AppPlaces.self) private var places
    let shell: WebShell
    @ViewBuilder let card: Card
    /// Opens the card's thread by itself.
    let openThread: () -> Void
    /// Without what a keyboard takes, or it would turn the layout around.
    @State private var size = CGSize.zero

    private enum Arrangement { case across, down, alone }

    private var arrangement: Arrangement {
        if size.width >= 800 { return .across }
        return size.height >= 900 && size.width >= 440 ? .down : .alone
    }

    var body: some View {
        let layout =
            arrangement == .down
            ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
        let thread = arrangement == .alone ? nil : places.beside
        layout {
            card.frame(
                maxWidth: arrangement == .across && thread != nil ? size.width * 0.46 : .infinity,
                maxHeight: arrangement == .down && thread != nil ? size.height * 0.46 : .infinity)
            if let thread {
                Divider().ignoresSafeArea(edges: arrangement == .across ? .vertical : [])
                VStack(spacing: 0) {
                    ThreadTitleRow(shell: shell, thread: thread, open: openThread)
                    PageSpot(shell: shell, pane: .beside(thread))
                }
                .modifier(TakesHeader(shell: shell, isOnShow: places.holder == .beside(thread)))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            Color.clear.ignoresSafeArea(.keyboard)
                .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
        }
        .onChange(of: arrangement != .alone, initial: true) { _, isRoomy in
            places.hasRoomBeside = isRoomy
        }
    }
}

/// Above a thread that has no bar of its own.
private struct ThreadTitleRow: View {
    let shell: WebShell
    let thread: ThreadReference
    let open: () -> Void

    var body: some View {
        HStack {
            ThreadTitle(shell: shell, thread: thread)
            Spacer(minLength: 0)
            Button("Show only the thread", systemImage: "arrow.up.left.and.arrow.down.right", action: open)
                .labelStyle(.iconOnly)
                .frame(minWidth: 44, minHeight: 44)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 4)
    }
}

/// The way back to the thread that sent the person here.
private struct BackToOrigin: View {
    @Environment(AppModel.self) private var model
    @Environment(AppPlaces.self) private var places
    let thread: ThreadReference

    var body: some View {
        let title = model.board.title(of: thread) ?? "Thread"
        Button("Back to \(title)", systemImage: "chevron.backward", action: places.goBack)
            .accessibilityIdentifier("back-to-thread")
    }
}
