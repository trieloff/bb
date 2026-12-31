import SwiftUI

/// A thread's messages, with what can be done with them.
struct ThreadMessages: View {
    @Environment(AppModel.self) private var model
    let shell: WebShell
    let conversation: Conversation
    @State private var show = PictureShow()
    @State private var passedOn: SharingDesk?

    var body: some View {
        ConversationView(
            conversation: conversation,
            isIdle: { [weak conversations = shell.conversation] in conversations?.isIdle ?? true },
            onActivity: shell.conversation.stir,
            onScroll: { shell.conversation.isScrolling = $0 },
            keepsKeyboard: { shell.composer.hasMenu }
        )
        .id(ObjectIdentifier(conversation))
        .environment(conversation)
        .environment(\.messageActions, actions)
        .environment(\.sendingShell, shell)
        .environment(shell.look)
        .environment(\.openURL, OpenURLAction(handler: open))
        .opensPictures(in: show)
        .presentsSheet(item: $passedOn) { desk in
            SharingScreen(desk: desk) { arrival in
                passedOn = nil
                guard let arrival, desk.target == .new else { return }
                shell.open(
                    ThreadReference(
                        profileID: shell.profile.id, threadID: arrival.threadID,
                        projectID: arrival.projectID
                    ).path)
            }
            #if os(visionOS)
                .frame(width: 560, height: 680)
            #endif
        }
        .onChange(of: conversation.phase) { _, phase in
            if case .failed = phase { shell.conversation.giveUp(on: conversation) }
        }
        // What its automations are called.
        .background {
            Presence(conversation: conversation) {
                await model.board.news.readAppointments(of: conversation.threadID)
            }
        }
    }

    /// Says where the pile is, for the panel to open from.
    private static let pile = UUID()

    private var thread: ThreadReference {
        ThreadReference(
            profileID: shell.profile.id, threadID: conversation.threadID,
            projectID: conversation.projectID)
    }

    /// Only what the page, its server and the agent can do.
    private var actions: MessageActions {
        var actions = MessageActions()
        if conversation.about?.isClosed == false {
            actions.reply = { shell.composer.quote($0) }
        }
        if conversation.plugins.contains("side-chat") {
            actions.sideChat = { shell.side.open(.sideChat(about: $0), in: thread) }
        }
        actions.passOn = { text, message in
            let origin = SharedMatter.Origin(threadID: conversation.threadID, message: message)
            passedOn = SharingDesk(
                SharedMatter(text: text, origin: origin), project: conversation.projectID,
                server: SharingServer(shell.composer.server))
        }
        actions.queue = { frame in
            shell.composer.place(.queue, at: frame, in: Self.pile)
            shell.composer.interrupt()
            shell.openPill = .queue
        }
        if conversation.canFork {
            actions.fork = { answer in
                Task {
                    guard let fork = await conversation.fork(from: answer) else { return }
                    shell.open(
                        ThreadReference(
                            profileID: shell.profile.id, threadID: fork.id, projectID: fork.projectID
                        ).path)
                }
            }
        }
        actions.card = {
            #if targetEnvironment(macCatalyst)
                if let entry = shell.waiting.first(where: { $0.threadID == thread.threadID && $0.isOnCard }) {
                    return shell.show(entry)
                }
            #endif
            shell.composer.requestFocus(false)
            shell.isShowingCard = shell.hasOpenCard
        }
        // The page's own address changes with every thread.
        if let page = ServerAddress.pageURL(server: shell.profile.serverURL, path: thread.path) {
            actions.link = { URL(string: "\(page.absoluteString)#msg=\($0)") }
        }
        return actions
    }

    private func item(_ link: SurfaceLink) -> SideItem {
        if link.path.hasPrefix("/"), let file = FileLink(whole: link.path) { return .link(file) }
        guard !link.isInWorkspace else { return .path(link.path) }
        let place = SideFile.Place.storage(
            environmentID: conversation.about?.environmentID, threadID: conversation.threadID)
        return .file(SideFile(place: place, path: link.path))
    }

    private func open(_ url: URL) -> OpenURLAction.Result {
        if let link = MessageLink(url) {
            switch link {
            case .thread(let id, let message): shell.open(threadID: id, message: message)
            case .project, .name: break
            }
            return .handled
        }
        if let link = SurfaceLink(url) {
            shell.side.open(item(link), in: thread)
            return .handled
        }
        if let path = ServerAddress.pagePath(url, of: shell.profile.serverURL) {
            shell.open(path, message: MessageLink.message(url.fragment()))
            return .handled
        }
        if LinkCall.hasKey(url) { return .discarded }
        // The system might give it to the official app.
        if case .page(let path, let message)? = AppModel.link(url) {
            shell.open(path, message: message)
            return .handled
        }
        guard let link = FileLink(url.relativeString) else { return .systemAction }
        if let picture = link.picture, conversation.open(link: picture, in: show) { return .handled }
        shell.side.open(.link(link), in: thread)
        return .handled
    }
}

struct ConversationView: View {
    @Environment(\.entriesStandApart) private var entriesStandApart
    @Environment(\.messageActions) private var actions
    @Environment(\.threadColumn) private var column
    let conversation: Conversation
    var onActivity: () -> Void
    /// Whether it moves now.
    var onScroll: (Bool) -> Void
    /// Whether a touch means something else than being done with writing.
    var keepsKeyboard: () -> Bool
    @State private var keeper: ScrollKeeper
    @State private var isAtEnd = true
    @State private var selected: Selected?
    @State private var edited: Edited?
    @State private var panels = EdgeInsets()

    /// Where the messages are, for the keeper.
    nonisolated static let space = "messages"

    init(
        conversation: Conversation, isIdle: @escaping () -> Bool = { true },
        onActivity: @escaping () -> Void = {},
        onScroll: @escaping (Bool) -> Void = { _ in }, keepsKeyboard: @escaping () -> Bool = { false }
    ) {
        self.conversation = conversation
        self.onActivity = onActivity
        self.onScroll = onScroll
        self.keepsKeyboard = keepsKeyboard
        _keeper = State(initialValue: ScrollKeeper(for: conversation, isIdle: isIdle))
    }

    private struct Edited: Identifiable {
        let message: UserMessage
        var id: String { message.id }
    }

    private struct Selected: Identifiable {
        let id = UUID()
        let text: String
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                RoomForSky(threadID: conversation.threadID)
                    .onGeometryChange(for: Double.self) { $0.size.height } action: {
                        keeper.note(header: $0)
                    }
                if conversation.hasOlder { OlderEntries(conversation: conversation) }
                TimelineRows(conversation: conversation, keeper: keeper)
                RunningRow()
                let waiting = conversation.pending.waiting
                if !waiting.isEmpty { WaitingPile(messages: waiting) }
                if let echo = conversation.echo { EchoRow(echo: echo) }
            }
            .frame(width: column.width)
            .background { ScrollKeeperPlace(keeper: keeper) }
            .padding(.leading, column.lead)
            .padding(.trailing, column.trail)
            .padding(.vertical, RowSight.edge)
            .coordinateSpace(.named(Self.space))
        }
        .modifier(HandheldScrolling(keepsKeyboard: keepsKeyboard))
        .onScrollGeometryChange(for: Bool.self) { geometry in
            geometry.visibleRect.maxY >= geometry.contentSize.height + geometry.contentInsets.bottom
                - ScrollKeeper.slack
        } action: { _, isAtEnd in
            self.isAtEnd = isAtEnd
            // Older ones go then, and what the person wrote there would go with them.
            if isAtEnd, !keeper.sight.hasWriting { conversation.release() }
        }
        .onScrollGeometryChange(for: EdgeInsets.self, of: \.contentInsets) { _, _ in
            keeper.roomChanged()
        }
        .background { ScrollKeeperPlace(keeper: keeper, isBehind: true) }
        .onGeometryChange(for: EdgeInsets.self) { [entriesStandApart] proxy in
            let insets = proxy.safeAreaInsets
            return entriesStandApart
                ? .init(top: 0, leading: insets.leading, bottom: 0, trailing: insets.trailing) : .init()
        } action: {
            panels = $0
        }
        .onScrollPhaseChange { _, phase in
            guard !conversation.waits else { return }
            if phase.isScrolling { onActivity() }
            onScroll(phase.isScrolling)
        }
        .onChange(of: conversation.phase, initial: true) { _, phase in
            if !conversation.waits, phase == .ready { onActivity() }
        }
        .onChange(of: conversation.sentCount) { keeper.goToEnd() }
        .onChange(of: conversation.echo?.id) { _, id in if id != nil { keeper.goToEnd() } }
        .onChange(of: conversation.pending.waiting.count) { before, now in
            if now > before, isAtEnd || conversation.echo != nil { keeper.goToEnd() }
        }
        .overlay(alignment: .top) { Remark(conversation: conversation) }
        .overlayPreferenceValue(NewSinceLine.self) { line in
            GeometryReader { proxy in
                let end = proxy.size.height - 12
                let lift = line.map { EndButton.lift(from: end, off: proxy[$0]) } ?? 0
                ZStack {
                    if !isAtEnd {
                        EndButton(isRunning: conversation.working != nil, action: keeper.goToEnd)
                            .transition(.scale(0.6).combined(with: .opacity))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                .padding(.bottom, 12 + lift)
                .animation(.unlessStill(.snappy(duration: 0.2)), value: lift > 0)
                // Not further out: the messages would move along, as they do while a thread opens.
                .animation(.unlessStill(.snappy(duration: 0.2)), value: isAtEnd)
            }
        }
        .overlay {
            switch conversation.phase {
            case .loading: PatientProgress()
            case .gone:
                ContentUnavailableView("Thread is gone", systemImage: "bubble.left.and.bubble.right")
            case .ready, .failed: EmptyView()
            }
        }
        .environment(\.selectText, SelectTextAction { selected = Selected(text: $0) })
        .environment(\.messageActions, ownActions)
        .environment(\.panels, panels)
        .environment(\.scrollKeeper, keeper)
        .presentsSheet(item: $selected) { TextSelectionSheet(text: $0.text) }
        .presentsSheet(item: $edited) { edited in
            MessageEditSheet(
                title: "Edit message", original: edited.message.raw,
                canBeEmpty: !edited.message.attachments.isEmpty,
                note: "Replaces everything after it.",
                action: "Send"
            ) { text in
                do {
                    try await conversation.edit(edited.message, text)
                    return nil
                } catch {
                    return error.localizedDescription
                }
            }
        }
        .background {
            Presence(conversation: conversation) {
                if conversation.phase == .ready { onActivity() }
                await conversation.follow()
            } onChange: {
                // Before the next frame, which has to have all that shows.
                keeper.sight.wait($0)
            }
        }
        .background { RecordingsRest(conversation: conversation) }
        .accessibilityIdentifier("conversation")
    }

    private var ownActions: MessageActions {
        var actions = actions
        if conversation.canEdit { actions.edit = { edited = Edited(message: $0) } }
        return actions
    }
}

/// Does something while the person is at the thread. It's a view of its own, for the messages to
/// stay as they are when the person comes or goes.
private struct Presence: View {
    let conversation: Conversation
    let action: () async -> Void
    var onChange: (_ waits: Bool) -> Void = { _ in }

    var body: some View {
        let waits = conversation.waits
        Color.clear.allowsHitTesting(false)
            .task(id: waits) { if !waits { await action() } }
            .onChange(of: waits) { _, waits in onChange(waits) }
    }
}

/// Only shows once it takes long enough to wonder.
private struct PatientProgress: View {
    @State private var isLong = false

    var body: some View {
        ProgressView().opacity(isLong ? 1 : 0)
            .task { if (try? await Task.sleep(for: .milliseconds(500))) != nil { isLong = true } }
    }
}

private struct TimelineRows: View {
    @Environment(\.threadHeight) private var height
    @Environment(\.threadColumn) private var column
    @Environment(\.dynamicTypeSize) private var typeSize
    let conversation: Conversation
    let keeper: ScrollKeeper
    @AccessibilityFocusState private var focus: Conversation.Entry.ID?
    @Environment(\.groupsForVoiceOver) private var groups

    var body: some View {
        let entries = conversation.entries
        let _ = keeper.sight.fit(.init(column, typeSize))
        let settlings = keeper.sight.settlings.count
        let known = entries.firstIndex(where: keeper.sight.knows)
        let first =
            known.map { $0..<entries.count }
            ?? RowSight.first(of: entries, at: conversation.aim?.id, in: height) { keeper.sight.expected($0).height }
        // Of one that waits, one after the other.
        let made = known == nil && keeper.sight.isWaiting ? 0..<0 : first
        let places = entries.enumerated().map { index, entry in
            keeper.sight.place(of: entry, isGuess: !made.contains(index))
        }
        // VoiceOver goes from one to the next, made or not.
        let shown = groups ? (rows: entries.indices.map { ($0, 0) }, after: 0) : keeper.sight.made(of: entries)
        ForEach(shown.rows.map { (index: $0.index, before: $0.before, entry: entries[$0.index]) }, id: \.entry.id) {
            index, before, entry in
            EntryPlace(
                entry: entry, place: places[index],
                gap: index > 0 ? entry.row.gap(after: entries[index - 1].row) : 0,
                order: groups ? Double(entries.count - index) : 0, conversation: conversation,
                keeper: keeper, focus: $focus
            )
            .padding(.top, before)
        }
        .transition(.identity)
        Room(height: shown.after) {}
        .onGeometryChange(for: Int.self) { _ in settlings } action: { _ in keeper.sight.hasSettled() }
        .onChange(of: conversation.aim, initial: true) { _, aim in
            guard let aim else { return focus = nil }
            keeper.sight.make(aim.id)
            focus = aim.id
        }
        .onChange(of: entries.count) { keeper.sight.forget(but: conversation.entries) }
    }
}

/// An entry, or only the room for it while it's far from view.
private struct EntryPlace: View {
    let entry: Conversation.Entry
    let place: RowSight.Place
    let gap: Double
    /// Higher for what comes sooner, as those that aren't made yet would come after all that
    /// are. Only VoiceOver needs it: it changes in every row with each entry that comes.
    let order: Double
    let conversation: Conversation
    let keeper: ScrollKeeper
    let focus: AccessibilityFocusState<Conversation.Entry.ID?>.Binding
    @Environment(\.groupsForVoiceOver) private var groups

    var body: some View {
        if groups, case .message(let message) = entry.row {
            room
                .overlay(alignment: .top) {
                    TurnHeading(message: message)
                        .padding(.top, gap)
                        .accessibilityFocused(focus, equals: entry.id)
                }
                .accessibilityElement(children: .contain)
                .accessibilitySortPriority(order)
        } else if groups {
            room.accessibilityFocused(focus, equals: entry.id).accessibilityElement(children: .contain)
                .accessibilitySortPriority(order)
        } else {
            // Only on a container of its own: here an order, even 0, would have the first button
            // of a row take all of the row, and a touch in its middle miss it.
            room.accessibilityFocused(focus, equals: entry.id)
        }
    }

    private var room: some View {
        Room(height: (place.isMade ? place.room : place.height ?? 0).map { $0 + gap }) {
            if place.isMade {
                EntryView(entry: entry)
                    .onGeometryChange(for: Double.self) { $0.size.height } action: {
                        keeper.sight.note(entry, height: $0)
                    }
                    .background { AimedAt(entry: entry, conversation: conversation, keeper: keeper) }
                    .environment(\.rowPlace, place)
                    .padding(.top, gap)
                    .transition(.identity)
            }
        }
    }
}

/// Reads its entry by itself, so that a change draws only this one again.
private struct EntryView: View {
    @Environment(\.entriesStandApart) private var entriesStandApart
    let entry: Conversation.Entry

    var body: some View {
        if entriesStandApart, entry.row.canStandApart {
            Apart { row }
        } else {
            row
        }
    }

    private var row: some View {
        EntryRow(entry: entry).environment(\.picturePlace, entry.id)
    }
}

/// Reads it where it's drawn.
private struct EntryRow: View {
    let entry: Conversation.Entry

    var body: some View { TimelineRowView(row: entry.row) }
}

extension TimelineRow {
    /// Not what tells the conversation where it is, nor what asks how much of it is in view.
    fileprivate var canStandApart: Bool {
        switch self {
        case .answer(let answer): answer.text.canStandApart
        case .notice(let notice): notice.text.canStandApart
        case .message(let message): message.text.canStandApart
        case .divider: false
        case .activity, .run, .mail, .fault: true
        }
    }
}

extension MessageText {
    fileprivate var canStandApart: Bool { blocks.allSatisfy(\.canStandApart) }
}

extension MessageText.Block {
    fileprivate var canStandApart: Bool {
        switch self {
        case .page, .unfinishedPage, .surface, .unfinishedSurface: false
        case .quote(let blocks): blocks.allSatisfy(\.canStandApart)
        case .list(let items): items.allSatisfy { $0.blocks.allSatisfy(\.canStandApart) }
        default: true
        }
    }
}

/// Loads the entries before the first one while it can be seen.
private struct OlderEntries: View {
    private struct Need: Equatable {
        var isVisible: Bool
        var first: String?
    }

    let conversation: Conversation
    @State private var isVisible = false

    var body: some View {
        ProgressView()
            .controlSize(.small)
            .opacity(conversation.isLoadingOlder ? 1 : 0)
            .frame(maxWidth: .infinity, minHeight: RowSight.older)
            .onScrollVisibilityChange(threshold: 0.1) { isVisible = $0 }
            .task(id: Need(isVisible: isVisible, first: conversation.entries.first?.id)) {
                guard isVisible else { return }
                // What just came in may still be moving this out of sight.
                try? await Task.sleep(for: .milliseconds(150))
                if !Task.isCancelled { await conversation.loadOlder() }
            }
            .accessibilityLabel("Loading earlier messages")
            .accessibilityHidden(!conversation.isLoadingOlder)
            // Before all entries, which have their own.
            .accessibilitySortPriority(.greatestFiniteMagnitude)
    }
}

/// Tells the keeper where the entry is that the person was led to, and shows
/// which one it is if that's a message.
private struct AimedAt: View {
    let entry: Conversation.Entry
    let conversation: Conversation
    let keeper: ScrollKeeper

    var body: some View {
        if let aim = conversation.aim, aim.id == entry.id {
            Mark(isSeen: aim.isMessage)
                .onGeometryChange(for: Double.self) { [depth = aim.depth] in
                    let frame = $0.frame(in: .named(ConversationView.space))
                    return frame.minY + depth * frame.height
                } action: {
                    keeper.place(aim, at: $0)
                }
                .id(aim.turn)
        }
    }

    private struct Mark: View {
        let isSeen: Bool
        @State private var isFading = false

        var body: some View {
            RoundedRectangle(cornerRadius: 16)
                .fill(Shade.link.opacity(isSeen && !isFading ? 0.16 : 0))
                .padding(-10)
                .animation(.easeOut(duration: 0.8).delay(1.6), value: isFading)
                .onAppear { isFading = true }
        }
    }
}

/// Says for a moment why what the person wanted didn't come about.
private struct Remark: View {
    let conversation: Conversation

    var body: some View {
        ZStack {
            if let remark = conversation.remark {
                Text(remark)
                    .font(.subheadline)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .floats(in: .capsule)
                    .padding(12)
                    .transition(.opacity)
                    .task(id: remark) {
                        AccessibilityNotification.Announcement(remark).post()
                        guard (try? await Task.sleep(for: .seconds(5))) != nil else { return }
                        conversation.say(nil)
                    }
            }
        }
        .animation(.easeOut(duration: 0.2), value: conversation.remark)
    }
}

/// Lets the messages fade out under the bar, and put the keyboard away.
private struct HandheldScrolling: ViewModifier {
    let keepsKeyboard: () -> Bool

    func body(content: Content) -> some View {
        #if os(visionOS)
            content
        #else
            content
                .scrollEdgeEffectStyle(.soft, for: .top)
                .scrollDismissesKeyboard(.interactively)
                .simultaneousGesture(
                    SpatialTapGesture(coordinateSpace: .global).onEnded { tap in
                        // A surface has fields of its own to write in.
                        guard !keepsKeyboard(), !UIApplication.isField(at: tap.location) else { return }
                        UIApplication.stopWriting()
                    })
        #endif
    }
}

/// Goes back to the end, and tells that there's something going on there.
struct EndButton: View {
    private static let side = 40.0
    private static let gap = 8.0

    let isRunning: Bool
    let action: () -> Void

    /// How far above its place the button has to be to leave the line free.
    static func lift(from end: Double, off line: CGRect) -> Double {
        let isUnder = line.maxY + gap > end - side && line.minY - gap < end
        return isUnder ? end - line.minY + gap : 0
    }

    var body: some View {
        Button(action: action) {
            Label("Go to the latest message", systemImage: "arrow.down")
                .labelStyle(.iconOnly)
                .font(.body.bold())
                .frame(width: Self.side, height: Self.side)
        }
        .buttonStyle(.plain)
        .accessibilityValue(isRunning ? "The agent is working" : "")
        .floats(in: .circle, isButton: true)
        .overlay(alignment: .topTrailing) {
            if isRunning { Circle().fill(Shade.link).frame(width: 10, height: 10) }
        }
    }
}
