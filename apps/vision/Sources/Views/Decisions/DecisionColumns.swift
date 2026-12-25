import QuickLook
import SwiftUI

/// Which entry a wide window has in view, and what was begun about it. Once it's
/// done, the next one takes its place.
@MainActor
@Observable
final class DecisionFocus {
    var selection: DecisionInbox.Entry.ID?
    /// The entry in view, which stays for a moment once it's dealt with.
    private(set) var shown: DecisionInbox.Entry?
    /// Answers begun, by what they answer.
    var drafts: [String: String] = [:]

    func follow(_ before: [DecisionInbox.Entry], _ now: [DecisionInbox.Entry]) {
        let next = DecisionInbox.successor(
            of: selection, in: now.map(\.id), before: before.map(\.id))
        guard shown != nil, let selection, next != selection else {
            selection = next
            return show(now)
        }
        // Another one's buttons shouldn't be where a finger still is.
        Task {
            try? await Task.sleep(for: .seconds(0.6))
            if self.selection == selection { self.selection = next }
        }
    }

    func show(_ entries: [DecisionInbox.Entry]) {
        let next = entries.first { $0.id == selection }
        withAnimation(shown == nil || next?.id == shown?.id ? nil : .default) { shown = next }
    }

    /// Goes to what a thread waits for.
    func show(first threadID: String?, in entries: [DecisionInbox.Entry]) {
        if let entry = entries.first(where: { $0.subject.id == threadID }) { selection = entry.id }
    }
}

/// What waits, in the list of a wide window.
struct DecisionQueue: View {
    @Environment(AppModel.self) private var model
    @Bindable var focus: DecisionFocus
    let open: (DecisionInbox.Subject) -> Void

    private var board: ThreadBoard { model.board }

    var body: some View {
        List(selection: $focus.selection) {
            ForEach(board.inbox?.groups ?? []) { group in
                Section {
                    ForEach(group.entries) { entry in
                        QueueRow(entry: entry)
                            .offersDecisionActions(
                                DecisionActions(board: board, entry: entry), open: open)
                    }
                } header: {
                    DecisionGroupTitle(board: board, group: group)
                }
            }
            if let quiet = board.inbox?.quiet, !quiet.isEmpty {
                QuietTurns(board: board, turns: quiet)
                    .listRowSeparator(.hidden)
                    .selectionDisabled()
            }
        }
        .listStyle(.sidebar)
        .accessibilityIdentifier("decision-queue")
        .animation(.default, value: board.inbox)
        .refreshable { await board.refreshAll() }
    }
}

/// The entry in view, with the reasons for it, and above what can be done about
/// it as a whole.
struct DecisionFront: View {
    @Environment(AppModel.self) private var model
    @Environment(\.barsRunDownSide) private var barsRunDownSide
    @Bindable var focus: DecisionFocus
    let open: (DecisionInbox.Subject) -> Void

    private var board: ThreadBoard { model.board }

    var body: some View {
        if let shown = focus.shown {
            VStack(spacing: 0) {
                if !hasBar {
                    HStack(spacing: 12) {
                        Spacer()
                        changes(shown)
                        openButton(shown)
                    }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.circle)
                    .controlSize(.large)
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                }
                DecisionDetail(board: board, entry: shown, drafts: $focus.drafts, open: open)
                    .id(shown.id)
                    .disabled(isDone(shown))
                    .opacity(isDone(shown) ? 0.4 : 1)
                    .transition(.opacity)
            }
            .toolbar {
                if hasBar {
                    ToolbarItemGroup(placement: .topBarLeading) {
                        changes(shown)
                        openButton(shown)
                    }
                }
            }
        } else if board.inbox?.count == 0 {
            NothingWaits().frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    /// Whether a bar above it has room for the buttons.
    private var hasBar: Bool {
        #if os(visionOS)
            false
        #else
            !barsRunDownSide
        #endif
    }

    private func changes(_ entry: DecisionInbox.Entry) -> some View {
        Group {
            DecisionActions(board: board, entry: entry).snooze
            if case .card(let card) = entry {
                ClearCardButton(board: board, card: card)
            } else {
                DecisionActions(board: board, entry: entry).finish
            }
        }
        .disabled(isDone(entry))
    }

    private func openButton(_ entry: DecisionInbox.Entry) -> some View {
        Button("Open thread", systemImage: "arrow.up.forward") { open(entry.subject) }
            .keyboardShortcut("o", modifiers: .command)
    }

    private func isDone(_ entry: DecisionInbox.Entry) -> Bool {
        board.inbox?.entries.contains { $0.id == entry.id } != true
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
                Text(outline).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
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
