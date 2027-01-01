import SwiftUI

/// What waits for the person. On a phone it's one card after the other. Beside
/// the list on an iPad and Apple Vision Pro stands the thread of the one chosen,
/// with what it waits for unfolded in its message box.
struct InboxTab: View {
    @Environment(AppPlaces.self) private var places
    let shell: WebShell

    private var focus: InboxFocus { shell.inbox }

    var body: some View {
        TabFrame(shell: shell, tab: .inbox, front: InboxFront(shell: shell, places: places)) { isDesk in
            items(isDesk)
                .toolbar {
                    if let origin = places.origin, !places.hasJourneyButtons {
                        ToolbarItem(placement: .topBarLeading) { BackToOrigin(thread: origin.thread) }
                    }
                }
        }
        .modifier(InboxKeys(shell: shell))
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

    private func open(_ entry: Attention.Entry) { places.open(entry, in: shell) }
}

/// What's beside the Inbox's list as long as that's no thread: the card, or that
/// nothing waits.
struct InboxFront: View {
    let shell: WebShell
    let places: AppPlaces

    private var focus: InboxFocus { shell.inbox }

    /// Nil once there's a thread. The navigation mustn't change its root between two
    /// of them, or it takes the next one away again.
    init?(shell: WebShell, places: AppPlaces) {
        if places.answersInThreads, places.isInboxInThread, places.threads[.inbox] != nil {
            return nil
        }
        if places.hasFoundInInbox { return nil }
        self.shell = shell
        self.places = places
    }

    var body: some View {
        InboxPage(
            focus: focus, part: focus.isOnDesk ? .card : .all,
            hasPile: !places.showsList && !places.hasFloatingSidebars
        ) { places.open($0, in: shell) }
        #if os(iOS)
            // Also behind the bar, which is white of its own.
            .containerBackground(Shade.ground, for: .navigation)
            // Above a talk there's no room for the tabs and one's own words. They come with the list.
            .toolbarVisibility(places.hasTalkBelow && !places.showsList ? .hidden : .automatic, for: .tabBar)
        #endif
    }
}

extension AppPlaces {
    /// Shows the thread of something that waits. Beside the Inbox's list it comes
    /// with choosing the entry.
    func open(_ entry: Attention.Entry, in shell: WebShell) {
        if tab == .inbox, answersInThreads, shell.inbox.isWaiting(entry.id) {
            shell.inbox.go(to: entry.id)
            uncoverThread()
        } else if let server = shell.model.activeProfileID {
            open(ThreadReference(
                profileID: server, threadID: entry.threadID, projectID: entry.projectID))
        }
    }
}

/// Keeps a window's tabs and what waits together: which is in front, which thread
/// is beside it, and what it shows over all of them.
struct InboxPlace: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(AppPlaces.self) private var places
    let shell: WebShell

    private var focus: InboxFocus { shell.inbox }
    private var attention: Attention? { model.board.desk.attention }

    private struct Standing: Equatable {
        let shell: ObjectIdentifier
        let isInFront, unfolds, hasList: Bool
    }

    private struct Sources: Equatable {
        let shell: ObjectIdentifier
        let attention: Attention?
        let first: String?
        let entry: Attention.Entry.ID?
    }

    /// The thread to have beside the list, if there's one.
    private struct Beside: Equatable {
        let entry: Attention.Entry.ID
        let thread: ThreadReference
    }

    func body(content: Content) -> some View {
        content
            .modifier(InboxSheets(focus: focus) { places.open($0, in: shell) })
            .onChange(
                of: Standing(
                    shell: ObjectIdentifier(shell), isInFront: places.tab == .inbox,
                    unfolds: places.answersInThreads, hasList: places.showsList), initial: true
            ) { before, now in
                // What waits is for another thread than what one was writing to.
                if now.isInFront, !before.isInFront, now.unfolds { UIApplication.stopWriting() }
                focus.isInFront = now.isInFront
                focus.unfolds = now.unfolds
                focus.hasList = now.hasList
            }
            .onChange(
                of: Sources(
                    shell: ObjectIdentifier(shell), attention: attention,
                    first: places.inboxFirst?.threadID, entry: places.inboxEntry), initial: true
            ) {
                focus.follow(attention, first: places.inboxFirst?.threadID)
                focus.seek(places.inboxEntry, of: places.inboxFirst?.threadID)
            }
            .onChange(of: beside, initial: true) { _, beside in
                places.entryInInbox = beside?.entry
                places.cardInInbox = places.answersInThreads ? nil : beside?.thread
                guard places.answersInThreads, attention != nil else { return }
                places.putBesideInbox(beside?.thread)
            }
            .onChange(of: focus.shown?.kind == .loose, initial: true) { _, isLoose in
                places.hasLooseEnds = isLoose
            }
            .onChange(of: places.answersInThreads) { _, isBeside in
                places.cardInInbox = isBeside ? nil : beside?.thread
                places.putBesideInbox(isBeside ? beside?.thread : nil)
            }
    }

    private var beside: Beside? {
        guard case .one(let entry) = focus.shown, let server = model.activeProfileID else { return nil }
        return Beside(
            entry: entry.id,
            thread: ThreadReference(
                profileID: server, threadID: entry.threadID, projectID: entry.projectID))
    }
}

/// What answering needs more room for, over all of the window.
struct InboxSheets: ViewModifier {
    @Environment(AppModel.self) private var model
    @Namespace private var space
    @Bindable var focus: InboxFocus
    let open: (Attention.Entry) -> Void

    func body(content: Content) -> some View {
        content
            .environment(\.pictureSpace, space)
            .presentsSheet(item: sheet(isLarge: false)) { sheet in
                switch sheet {
                case .pictures: EmptyView()
                case .plan(let entry): PlanSheet(focus: focus, entry: entry).colours(of: entry)
                case .secret(let entry): SecretEntrySheet(entry: entry, open: open).colours(of: entry)
                case .time(let entry, let withThread):
                    LaterSheet(focus: focus, entry: entry, withThread: withThread).colours(of: entry)
                case .later: PutOffList(focus: focus)
                case .command(let entry): CommandSheet(entry: entry).colours(of: entry)
                }
            }
            #if os(visionOS)
                .modifier(OpensDesigns(focus: focus))
            #else
                .presentsCover(item: sheet(isLarge: true)) { sheet in
                    if case .pictures(let entry, let index) = sheet {
                        DesignScreen(focus: focus, entry: entry, index: index, in: space).colours(of: entry)
                    }
                }
            #endif
            .modifier(ThreadActionPrompts(prompt: $focus.prompt) { _, _ in })
            .modifier(ActionFailureAlert())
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
                Text("Open items go unanswered.")
            }
    }

    private func sheet(isLarge: Bool) -> Binding<InboxSheet?> {
        Binding {
            focus.sheet?.isLarge == isLarge ? focus.sheet : nil
        } set: { sheet in
            // One that goes doesn't take the other along.
            if sheet != nil || focus.sheet?.isLarge == isLarge { focus.sheet = sheet }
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
    let shell: WebShell

    private var focus: InboxFocus { shell.inbox }
    private var isWriting: Bool { focus.isWriting || shell.composer.isEditing }

    func body(content: Content) -> some View {
        content.background { if !hasVoiceOver, !hasSwitches { keys } }
    }

    private var keys: some View {
        ZStack {
            key("Next card", .downArrow) { focus.move(by: 1, atOnce: true) }
            key("Next card", .rightArrow) { focus.move(by: 1, atOnce: true) }
            key("Card before", .upArrow) { focus.move(by: -1, atOnce: true) }
            key("Card before", .leftArrow) { focus.move(by: -1, atOnce: true) }
            Button("Undo") { Task { await model.board.desk.undo() } }
                .keyboardShortcut("z", modifiers: .command)
                .disabled(isWriting || model.board.desk.undoable == nil)
        }
        .disabled(
            places.tab != .inbox || places.thread != nil && !places.answersInThreads
                || places.page != nil || focus.sheet != nil)
        .opacity(0)
        .accessibilityHidden(true)
    }

    private func key(
        _ title: String, _ key: KeyEquivalent, action: @escaping () -> Void
    ) -> some View {
        Button(title, action: action).keyboardShortcut(key, modifiers: []).disabled(isWriting)
    }
}

/// The way back to the thread that sent the person here.
struct BackToOrigin: View {
    @Environment(AppModel.self) private var model
    @Environment(AppPlaces.self) private var places
    let thread: ThreadReference

    var body: some View {
        let title = model.board.title(of: thread) ?? "Thread"
        Button("Back to \(title)", systemImage: "chevron.backward", action: places.goBack)
            .accessibilityIdentifier("back-to-thread")
    }
}
