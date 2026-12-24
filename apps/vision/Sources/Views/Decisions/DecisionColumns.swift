import QuickLook
import SwiftUI

/// The inbox in a wide window: what waits on one side, and the one to decide on
/// now on the other, with the reasons for it. Once that's done, the next one
/// takes its place.
struct DecisionColumns: View {
    @Environment(AppModel.self) private var model
    let width: Double
    @Binding var selection: DecisionInbox.Entry.ID?
    let open: (DecisionInbox.Subject) -> Void
    /// The entry in view, which stays for a moment once it's dealt with.
    @State private var shown: DecisionInbox.Entry?
    /// Answers begun, by what they answer.
    @State private var drafts: [String: String] = [:]

    private var board: ThreadBoard { model.board }
    private var entries: [DecisionInbox.Entry] { board.inbox?.entries ?? [] }

    var body: some View {
        HStack(spacing: 0) {
            queue.frame(width: width < 800 ? 290 : 330)
            Divider().ignoresSafeArea(edges: .vertical)
            detail.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onChange(of: entries, initial: true) { before, now in follow(before, now) }
        .onChange(of: selection) { show() }
        .toolbar { toolbar }
        #if !os(visionOS)
            .toolbar(removing: .title)
        #endif
    }

    private var queue: some View {
        List(selection: $selection) {
            ForEach(board.inbox?.groups ?? []) { group in
                Section {
                    ForEach(group.entries) { entry in
                        QueueRow(entry: entry)
                            .offersDecisionActions(actions(entry), open: open)
                            .modifier(QueueRowStyle(isSelected: entry.id == selection))
                    }
                } header: {
                    DecisionGroupTitle(board: board, group: group).modifier(QueueInsets())
                }
            }
            if let quiet = board.inbox?.quiet, !quiet.isEmpty {
                QuietTurns(board: board, turns: quiet)
                    .modifier(QueueInsets())
                    .listRowSeparator(.hidden)
                    .selectionDisabled()
            }
        }
        #if os(visionOS)
            .listStyle(.sidebar)
        #else
            .listStyle(.plain)
        #endif
        .scrollContentBackground(.hidden)
        .accessibilityIdentifier("decision-queue")
        .animation(.default, value: board.inbox)
    }

    @ViewBuilder
    private var detail: some View {
        if let shown {
            DecisionDetail(board: board, entry: shown, drafts: $drafts, open: open)
                .id(shown.id)
                .disabled(isDone(shown))
                .opacity(isDone(shown) ? 0.4 : 1)
                .transition(.opacity)
        } else if let inbox = board.inbox, inbox.count == 0, !inbox.quiet.isEmpty {
            NothingWaits()
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        #if !os(visionOS)
            // Above the list it's the title of, rather than between the two.
            ToolbarItem(placement: .topBarLeading) {
                Text("Decisions").font(.headline).fixedSize().accessibilityAddTraits(.isHeader)
            }
            .sharedBackgroundVisibility(.hidden)
        #endif
        if let shown {
            #if os(visionOS)
                // One item: once their number changes, those of a bar are there to
                // see but not for VoiceOver.
                ToolbarItem(placement: .topBarTrailing) {
                    HStack(spacing: 12) {
                        changes(shown)
                        openButton(shown)
                    }
                    .buttonBorderShape(.circle)
                }
            #else
                ToolbarItemGroup(placement: .topBarTrailing) { changes(shown) }
                ToolbarItem(placement: .topBarTrailing) { openButton(shown) }
            #endif
        }
    }

    private func changes(_ entry: DecisionInbox.Entry) -> some View {
        Group {
            actions(entry).snooze
            if case .card(let card) = entry {
                ClearCardButton(board: board, card: card)
            } else {
                actions(entry).finish
            }
        }
        .disabled(isDone(entry))
    }

    private func openButton(_ entry: DecisionInbox.Entry) -> some View {
        Button("Open thread", systemImage: "arrow.up.forward") { open(entry.subject) }
            .keyboardShortcut("o", modifiers: .command)
    }

    private func actions(_ entry: DecisionInbox.Entry) -> DecisionActions {
        DecisionActions(board: board, entry: entry)
    }

    private func isDone(_ entry: DecisionInbox.Entry) -> Bool {
        !entries.contains { $0.id == entry.id }
    }

    // MARK: - Which one is in view

    private func follow(_ before: [DecisionInbox.Entry], _ now: [DecisionInbox.Entry]) {
        let next = DecisionInbox.successor(
            of: selection, in: now.map(\.id), before: before.map(\.id))
        guard shown != nil, let selection, next != selection else {
            selection = next
            return show()
        }
        // Another one's buttons shouldn't be where a finger still is.
        Task {
            try? await Task.sleep(for: .seconds(0.6))
            if self.selection == selection { self.selection = next }
        }
    }

    private func show() {
        let next = entries.first { $0.id == selection }
        withAnimation(shown == nil || next?.id == shown?.id ? nil : .default) { shown = next }
    }
}

/// The space beside a row; on Apple Vision Pro the system's is right.
private struct QueueInsets: ViewModifier {
    func body(content: Content) -> some View {
        #if os(visionOS)
            content
        #else
            content.listRowInsets(.horizontal, 20)
        #endif
    }
}

private struct QueueRowStyle: ViewModifier {
    let isSelected: Bool

    func body(content: Content) -> some View {
        #if os(visionOS)
            content
        #else
            // The system's highlight would have the accent behind words in the
            // accent, and go from one edge to the other.
            content
                .environment(\.backgroundProminence, .standard)
                .modifier(QueueInsets())
                .listRowSeparator(.hidden)
                .listRowBackground(
                    RoundedRectangle(cornerRadius: 16)
                        .fill(.fill.secondary)
                        .opacity(isSelected ? 1 : 0)
                        .padding(.horizontal, 8))
        #endif
    }
}

/// An entry as it's listed: whose it is, and what it's about.
private struct QueueRow: View {
    let entry: DecisionInbox.Entry

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(entry.subject.title).font(.headline).lineLimit(1)
                Spacer(minLength: 0)
                TimelineView(.everyMinute) { context in
                    Text(entry.subject.date.age(at: context.date))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .layoutPriority(1)
            }
            if !entry.gist.isEmpty {
                Text(entry.gist).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
            }
            if let outline = entry.outline {
                Text(outline).font(.footnote).foregroundStyle(outlineStyle).lineLimit(1)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }

    private var outlineStyle: AnyShapeStyle {
        #if os(visionOS)
            // The accent is as light as the glass.
            AnyShapeStyle(.secondary)
        #else
            AnyShapeStyle(.tint)
        #endif
    }
}

/// One entry, with room for all of it.
private struct DecisionDetail: View {
    let board: ThreadBoard
    let entry: DecisionInbox.Entry
    @Binding var drafts: [String: String]
    let open: (DecisionInbox.Subject) -> Void
    /// The question the person writes an answer to, and what becomes of it.
    @State private var reply: (question: String, send: (String) -> Void)?
    @State private var request: DecisionRequest?
    @State private var answer: MessageText?
    @State private var isReading = true
    /// Finds the files and pictures an answer has.
    @State private var conversation: Conversation?
    @State private var file: URL?

    private static let measure = 680.0

    var body: some View {
        GeometryReader { proxy in
            List {
                Group {
                    header
                    decision
                    latest
                }
                .listRowBackground(Color.clear)
                .selectionDisabled()
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            // Longer lines are hard to read.
            .contentMargins(
                .horizontal, max(12, (proxy.size.width - Self.measure) / 2), for: .scrollContent)
            .accessibilityIdentifier("decision-detail")
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if let reply {
                ReplyBar(
                    question: reply.question, text: draft(of: reply.question), send: reply.send
                ) { self.reply = nil }
                .frame(maxWidth: Self.measure)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.snappy, value: reply == nil)
        .presentsDecisions($request)
        .quickLookPreview($file)
        .environment(\.openURL, OpenURLAction(handler: follow))
        .task(id: entry.subject) {
            conversation = board.session.map {
                Conversation(
                    threadID: entry.subject.id, projectID: entry.subject.projectID, session: $0)
            }
            answer = await board.latestAnswer(in: entry.subject.id) ?? answer
            isReading = false
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(entry.subject.title).font(.title2.bold())
                .accessibilityAddTraits(.isHeader)
            TimelineView(.everyMinute) { context in
                Text(entry.subject.caption(at: context.date))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.bottom, 4)
        .listRowSeparator(.hidden)
    }

    // MARK: - What to decide

    @ViewBuilder
    private var decision: some View {
        switch entry {
        case .card(let card):
            Text(card.summary).listRowSeparator(.hidden)
            DecisionCardItems(board: board, card: card, hasHeadings: true, present: present)
        case .failure(let failure):
            if !failure.account.isEmpty { Text(failure.account).listRowSeparator(.hidden) }
            controls
        case .approval(let approval):
            Text("Waiting for your approval\(approval.detail == nil ? "." : ":")")
                .listRowSeparator(.hidden)
            if let detail = approval.detail {
                Text(detail).font(.callout.monospaced()).textSelection(.enabled)
                    .listRowSeparator(.hidden)
            }
            controls
        case .inquiry, .stalled:
            controls
        case .unread:
            if board.decisionFailures[entry.subject.id] != nil { controls }
        }
    }

    private var controls: some View {
        DecisionControls(board: board, entry: entry, open: open, present: present)
            .padding(.vertical, 4)
            .listRowSeparator(.hidden)
    }

    /// There's room for writing without covering the reasons.
    private func present(_ request: DecisionRequest) {
        if case .reply(let question, let send) = request {
            reply = (question, send)
        } else {
            self.request = request
        }
    }

    private func draft(of question: String) -> Binding<String> {
        let key = "\(entry.id)/\(question)"
        return Binding { drafts[key] ?? "" } set: { drafts[key] = $0 }
    }

    // MARK: - The reasons

    @ViewBuilder
    private var latest: some View {
        let excerpt: String? =
            switch entry {
            case .stalled(let turn), .unread(let turn): turn.excerpt
            default: nil
            }
        if case .unread = entry {
        } else if answer != nil || excerpt?.isEmpty == false {
            latestTitle
        }
        if let answer, let conversation {
            MessageTextView(text: answer)
                .environment(conversation)
                // A row otherwise cuts text in a list short.
                .fixedSize(horizontal: false, vertical: true)
                .listRowSeparator(.hidden)
        } else if isReading {
            ProgressView().frame(maxWidth: .infinity).listRowSeparator(.hidden)
        } else if let excerpt, !excerpt.isEmpty {
            Text(excerpt).listRowSeparator(.hidden)
        }
    }

    private var latestTitle: some View {
        Text("Latest answer")
            .font(.headline)
            .foregroundStyle(.secondary)
            .padding(.top, 20)
            .listRowSeparator(.hidden, edges: .bottom)
            .accessibilityAddTraits(.isHeader)
    }

    private func follow(_ url: URL) -> OpenURLAction.Result {
        if case .thread(let id, _) = MessageLink(url) { return open(id) }
        if let server = board.session?.profile,
            let path = ServerAddress.pagePath(url, of: server.serverURL),
            let thread = ThreadReference(profileID: server.id, path: path)
        {
            return open(thread.threadID)
        }
        if let scheme = url.scheme, scheme != "file" { return .systemAction }
        let path = url.path(percentEncoded: false)
        // A line in the file may follow.
        Task { file = await conversation?.file(String(path.prefix { $0 != ":" })) }
        return .handled
    }

    private func open(_ threadID: String) -> OpenURLAction.Result {
        guard let thread = board.thread(threadID) else { return .systemAction }
        open(
            .init(
                id: thread.id, projectID: thread.projectID, projectName: thread.projectName,
                title: thread.title, date: thread.updatedAt))
        return .handled
    }
}

/// Where the person writes an answer of their own, below what it's about.
private struct ReplyBar: View {
    let question: String
    @Binding var text: String
    let send: (String) -> Void
    let close: () -> Void
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(question).font(.footnote).foregroundStyle(.secondary).lineLimit(2)
                Spacer(minLength: 0)
                Button("Cancel", systemImage: "xmark", action: close)
                    .labelStyle(.iconOnly)
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .contentShape(.rect.inset(by: -12))
                    .keyboardShortcut(.cancelAction)
            }
            HStack(alignment: .bottom, spacing: 12) {
                TextField("Your answer", text: $text, axis: .vertical)
                    .lineLimit(1...8)
                    .focused($isFocused)
                    .frame(minHeight: 34)
                    .accessibilityIdentifier("decision-reply")
                Button("Send", systemImage: "arrow.up") {
                    send(answer)
                    text = ""
                    close()
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.circle)
                .disabled(answer.isEmpty)
                .keyboardShortcut(.return, modifiers: .command)
            }
        }
        .padding(16)
        .floats(in: .rect(cornerRadius: 24))
        .padding(12)
        .task {
            #if os(visionOS)
                // It takes no notice while the bar moves in.
                try? await Task.sleep(for: .seconds(0.6))
            #endif
            isFocused = true
        }
    }

    private var answer: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
}
