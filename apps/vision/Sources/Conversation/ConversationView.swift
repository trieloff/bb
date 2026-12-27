import SwiftUI

/// A thread's messages, with what can be done with them.
struct ThreadMessages: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @AppStorage(Preference.textScale) private var textScale = 1.0
    let shell: WebShell
    let conversation: Conversation
    @State private var show = PictureShow()

    var body: some View {
        ConversationView(
            conversation: conversation, onActivity: shell.conversation.stir,
            keepsKeyboard: { shell.composer.hasMenu }
        )
        .id(ObjectIdentifier(conversation))
        .environment(conversation)
        .environment(\.messageActions, actions)
        .environment(shell.look)
        .dynamicTypeSize(typeSize.scaled(by: textScale))
        .environment(\.openURL, OpenURLAction(handler: open))
        .opensPictures(in: show)
        .onChange(of: conversation.phase) { _, phase in
            if case .failed = phase { shell.conversation.giveUp(on: conversation) }
        }
        // What its automations are called.
        .task(id: conversation.threadID) { await model.board.news.readAppointments(of: conversation.threadID) }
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
        if conversation.about?.isArchived == false {
            actions.reply = { shell.composer.quote($0) }
        }
        if conversation.plugins.contains("side-chat") {
            actions.sideChat = { shell.side.open(.sideChat(about: $0), in: thread) }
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
        if let page = shell.link {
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
            case .project: break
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
        guard let link = FileLink(url.relativeString) else { return .systemAction }
        if let picture = link.picture, conversation.open(link: picture, in: show) { return .handled }
        shell.side.open(.link(link), in: thread)
        return .handled
    }
}

extension DynamicTypeSize {
    /// The size the page's scale comes closest to.
    func scaled(by scale: Double) -> DynamicTypeSize {
        let sizes = Self.allCases
        let steps = Int(((scale - 1) / 0.15).rounded())
        guard let index = sizes.firstIndex(of: self) else { return self }
        return sizes[min(max(index + steps, 0), sizes.count - 1)]
    }
}

struct ConversationView: View {
    @Environment(\.messageActions) private var actions
    @Environment(\.threadColumn) private var column
    let conversation: Conversation
    var onActivity: () -> Void = {}
    /// Whether a touch means something else than being done with writing.
    var keepsKeyboard: () -> Bool = { false }
    @State private var keeper = ScrollKeeper()
    @State private var isAtEnd = true
    @State private var selected: Selected?
    @State private var edited: Edited?

    /// Where the messages are, for the keeper.
    nonisolated static let space = "messages"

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
                if conversation.hasOlder { OlderEntries(conversation: conversation) }
                TimelineRows(conversation: conversation, keeper: keeper)
                RunningRow()
                let waiting = conversation.pending.waiting
                if !waiting.isEmpty { WaitingPile(messages: waiting) }
                if let echo = conversation.echo { EchoRow(echo: echo) }
            }
            .frame(width: column.width)
            .padding(.leading, column.lead)
            .padding(.trailing, column.trail)
            .padding(.vertical, 16)
            .background { ScrollKeeperPlace(keeper: keeper) }
            .coordinateSpace(.named(Self.space))
        }
        .modifier(HandheldScrolling(keepsKeyboard: keepsKeyboard))
        .onScrollGeometryChange(for: Bool.self) { geometry in
            geometry.visibleRect.maxY >= geometry.contentSize.height + geometry.contentInsets.bottom
                - ScrollKeeper.slack
        } action: { _, isAtEnd in
            self.isAtEnd = isAtEnd
            if isAtEnd { conversation.release() }
        }
        .onScrollGeometryChange(for: EdgeInsets.self, of: \.contentInsets) { _, _ in
            keeper.roomChanged()
        }
        .background { ScrollKeeperPlace(keeper: keeper, isBehind: true) }
        .onScrollPhaseChange { _, phase in
            if phase.isScrolling { onActivity() }
        }
        .onChange(of: conversation.phase, initial: true) { _, phase in
            if phase == .ready { onActivity() }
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
                .animation(.snappy(duration: 0.2), value: lift > 0)
            }
        }
        .animation(.snappy(duration: 0.2), value: isAtEnd)
        .overlay {
            if conversation.phase == .loading { ProgressView() }
        }
        .environment(\.selectText, SelectTextAction { selected = Selected(text: $0) })
        .environment(\.messageActions, ownActions)
        .sheet(item: $selected) { TextSelectionSheet(text: $0.text) }
        .sheet(item: $edited) { edited in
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
        .task {
            keeper.takeGrowth = conversation.takeGrowth
            let conversation = conversation
            keeper.takeAim = { [weak conversation] in conversation?.aim }
            await conversation.follow()
        }
        .accessibilityIdentifier("conversation")
    }

    private var ownActions: MessageActions {
        var actions = actions
        if conversation.canEdit { actions.edit = { edited = Edited(message: $0) } }
        return actions
    }
}

private struct TimelineRows: View {
    let conversation: Conversation
    let keeper: ScrollKeeper
    @AccessibilityFocusState private var focus: Conversation.Entry.ID?

    var body: some View {
        let entries = conversation.entries
        ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
            EntryView(entry: entry)
                .background { AimedAt(entry: entry, conversation: conversation, keeper: keeper) }
                .accessibilityFocused($focus, equals: entry.id)
                .padding(.top, index > 0 ? entry.row.gap(after: entries[index - 1].row) : 0)
        }
        .onChange(of: conversation.aim) { _, aim in focus = aim?.id }
    }
}

/// Reads its entry by itself, so that a change draws only this one again.
private struct EntryView: View {
    let entry: Conversation.Entry

    var body: some View { TimelineRowView(row: entry.row).environment(\.picturePlace, entry.id) }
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
            .frame(maxWidth: .infinity, minHeight: 32)
            .onScrollVisibilityChange(threshold: 0.1) { isVisible = $0 }
            .task(id: Need(isVisible: isVisible, first: conversation.entries.first?.id)) {
                guard isVisible else { return }
                // What just came in may still be moving this out of sight.
                try? await Task.sleep(for: .milliseconds(150))
                if !Task.isCancelled { await conversation.loadOlder() }
            }
            .accessibilityLabel("Loading earlier messages")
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
                .onGeometryChange(for: Double.self) {
                    $0.frame(in: .named(ConversationView.space)).minY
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
        .floats(in: .circle, isButton: true)
        .overlay(alignment: .topTrailing) {
            if isRunning { Circle().fill(Shade.link).frame(width: 10, height: 10) }
        }
    }
}
