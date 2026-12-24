import SwiftUI

/// All that waits for the person, to deal with one after the other.
struct DecisionInboxView: View {
    @Environment(AppModel.self) private var model
    /// Opens the thread an entry is about.
    let open: (DecisionInbox.Subject) -> Void

    private var board: ThreadBoard { model.board }

    var body: some View {
        GeometryReader { proxy in
            DecisionInboxList(open: open)
                // Lines as long as the window is wide are hard to read.
                .safeAreaPadding(.horizontal, max(0, (proxy.size.width - 760) / 2))
        }
        .overlay { placeholder }
        .navigationTitle("Decisions")
        .refreshable { await board.refreshAll() }
        .task { await board.watchInbox() }
    }

    @ViewBuilder
    private var placeholder: some View {
        if let inbox = board.inbox {
            if inbox.count == 0, inbox.quiet.isEmpty {
                ContentUnavailableView(
                    "Nothing needs you", systemImage: "checkmark.circle",
                    description: Text("Questions, decisions and unread answers show up here."))
            }
        } else {
            ProgressView()
        }
    }
}

/// The same below the message box for a new thread, in the place the page has
/// for it.
struct HomeLayer: View {
    let shell: WebShell
    private static let fade = 16.0

    var body: some View {
        if let place = shell.home {
            GeometryReader { proxy in
                DecisionInboxList(open: open, rowBackground: Self.rowBackground)
                    .scrollContentBackground(.hidden)
                    .contentMargins(.horizontal, 0, for: .scrollContent)
                    .contentMargins(.top, Self.fade, for: .scrollContent)
                    .mask { mask }
                    .frame(width: place.width)
                    .padding(.leading, place.minX)
                    .padding(.top, max(0, place.minY - ConversationLayer.inset(proxy)))
            }
            // The page may have something over it, and suggestions may go there.
            .opacity(isCovered ? 0 : 1)
            .allowsHitTesting(!isCovered)
            .accessibilityHidden(isCovered)
        }
    }

    private var isCovered: Bool {
        shell.composer.state?.isCovered == true || shell.composer.suggestions != nil
    }

    private var mask: some View {
        VStack(spacing: 0) {
            LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom)
                .frame(height: Self.fade)
            Color.black
        }
        .ignoresSafeArea()
    }

    private func open(_ subject: DecisionInbox.Subject) {
        shell.open(
            ThreadReference(
                profileID: shell.profile.id, threadID: subject.id, projectID: subject.projectID
            ).path)
    }

    /// The page is white where a list's own background would be grey.
    private static var rowBackground: Color? {
        #if os(visionOS)
            nil
        #else
            Color(uiColor: .secondarySystemBackground)
        #endif
    }
}

struct DecisionInboxList: View {
    @Environment(AppModel.self) private var model
    /// Opens the thread an entry is about.
    let open: (DecisionInbox.Subject) -> Void
    /// Nil for the one lists have.
    var rowBackground: Color?
    @State private var request: DecisionRequest?

    private var board: ThreadBoard { model.board }

    var body: some View {
        List {
            if let inbox = board.inbox { sections(inbox).listRowBackground(rowBackground) }
        }
        .listStyle(.insetGrouped)
        .accessibilityIdentifier("decision-inbox")
        .animation(.default, value: board.inbox)
        .presentsDecisions($request)
    }

    @ViewBuilder
    private func sections(_ inbox: DecisionInbox) -> some View {
        section("Failed", inbox.failures, \.subject) { failure in
            row(failure.subject) {
                note(about(failure))
                buttons(failure.subject.id) {
                    DecisionButton("Retry", "arrow.clockwise", board, .retry(failure.subject.id))
                    DecisionButton("Dismiss", nil, board, .dismissFailure(of: failure.subject.id))
                }
            }
        }
        if !inbox.inquiries.isEmpty || !inbox.approvals.isEmpty {
            Section("Questions") {
                ForEach(inbox.inquiries, id: \.id) { inquiry in
                    row(inquiry.subject) {
                        InquiryQuestions(
                            questions: inquiry.questions,
                            isBusy: board.deciding[inquiry.subject.id] != nil
                        ) {
                            request = $0
                        } send: {
                            await board.decide(.answer(inquiry, with: $0))
                        }
                        DecisionFailure(board: board, threadID: inquiry.subject.id)
                    }
                }
                ForEach(inbox.approvals, id: \.subject) { approval in
                    row(approval.subject) {
                        note("Waiting for your approval\(approval.detail == nil ? "." : ":")")
                        if let detail = approval.detail {
                            Text(detail).font(.footnote.monospaced()).lineLimit(6)
                        }
                        Button("Review", systemImage: "arrow.up.forward") { open(approval.subject) }
                            .font(.subheadline.weight(.medium))
                            .buttonStyle(.bordered)
                    }
                }
            }
        }
        ForEach(inbox.cards, id: \.subject.id) { card in
            Section {
                row(card.subject) {
                    note(card.summary)
                } actions: {
                    clear(card)
                }
                .swipeActions(edge: .trailing) { clear(card).tint(.red) }
                DecisionCardItems(board: board, card: card) { request = $0 }
            } header: {
                if card.subject == inbox.cards.first?.subject { Text("Decision cards") }
            }
        }
        section("Stalled mid-turn", inbox.stalled, \.subject) { turn in
            row(turn.subject) {
                note(turn.excerpt, lines: 3)
                buttons(turn.subject.id) {
                    DecisionButton("Continue", "play.fill", board, .resume(turn.subject.id))
                }
            } actions: {
                markRead(turn.subject)
            }
            .modifier(ReadSwipe(board: board, threadID: turn.subject.id))
        }
        if !inbox.unread.isEmpty {
            Section {
                ForEach(inbox.unread, id: \.subject) { turn in
                    row(turn.subject) {
                        note(turn.excerpt, lines: 3)
                        DecisionFailure(board: board, threadID: turn.subject.id)
                    } actions: {
                        markRead(turn.subject)
                    }
                    .modifier(ReadSwipe(board: board, threadID: turn.subject.id))
                }
            } header: {
                HStack {
                    Text("Unread")
                    Spacer()
                    Button("Mark all read") { decide(.markRead(inbox.unread.map(\.subject.id))) }
                        .font(.footnote)
                        .textCase(nil)
                }
            }
        }
        if !inbox.quiet.isEmpty {
            Section {
                HStack {
                    Text(
                        inbox.quiet.count == 1
                            ? "1 turn ended with nothing for you."
                            : "\(inbox.quiet.count) turns ended with nothing for you."
                    )
                    .foregroundStyle(.secondary)
                    Spacer()
                    Button("Mark read") { decide(.markRead(inbox.quiet.map(\.threadId))) }
                        .buttonStyle(.borderless)
                }
                .font(.subheadline)
            }
        }
    }

    private func section<Entry>(
        _ title: LocalizedStringKey, _ entries: [Entry],
        _ subject: KeyPath<Entry, DecisionInbox.Subject>,
        @ViewBuilder row: @escaping (Entry) -> some View
    ) -> some View {
        Group {
            if !entries.isEmpty {
                Section(title) {
                    ForEach(entries, id: subject.appending(path: \.id)) { row($0) }
                }
            }
        }
    }

    // MARK: - Rows

    /// The thread it is about, which opens it, and what to do below.
    private func row(
        _ subject: DecisionInbox.Subject, @ViewBuilder content: () -> some View,
        @ViewBuilder actions: @escaping () -> some View = { EmptyView() }
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Button {
                open(subject)
            } label: {
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(subject.title).font(.headline).multilineTextAlignment(.leading)
                        TimelineView(.everyMinute) { context in
                            Text(subject.caption(at: context.date))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens the thread")
            content().labelStyle(.titleAndIcon).sizesDecisions()
        }
        .padding(.vertical, 6)
        .swipeActions(edge: .trailing) {
            Button("Snooze", systemImage: "alarm") { decide(.snooze(subject)) }.tint(.indigo)
        }
        .contextMenu {
            Button("Open thread", systemImage: "arrow.up.forward") { open(subject) }
            Button("Snooze", systemImage: "alarm") { decide(.snooze(subject)) }
            actions()
        }
    }

    @ViewBuilder
    private func note(_ text: String, lines: Int? = nil) -> some View {
        if !text.isEmpty {
            Text(text)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(lines)
        }
    }

    private func buttons(
        _ threadID: String, @ViewBuilder content: () -> some View
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8, content: content)
            DecisionFailure(board: board, threadID: threadID)
        }
    }

    private func clear(_ card: DecisionInbox.Card) -> some View {
        Button("Clear card", systemImage: "trash") { decide(.clearCard(of: card.subject.id)) }
    }

    private func markRead(_ subject: DecisionInbox.Subject) -> some View {
        Button("Mark read", systemImage: "envelope.open") { decide(.markRead([subject.id])) }
    }

    private func about(_ failure: DecisionInbox.Failure) -> String {
        [
            failure.parentTitle.map { "Worker of \($0)." }, failure.detail,
            failure.isArchived ? "It was archived after it failed." : nil,
        ].compactMap { $0 }.joined(separator: " ")
    }

    private func decide(_ call: DecisionCall) { Task { await board.decide(call) } }
}

/// Reads a turn off with a swipe, as in Mail.
private struct ReadSwipe: ViewModifier {
    let board: ThreadBoard
    let threadID: String

    func body(content: Content) -> some View {
        content.swipeActions(edge: .leading) {
            Button("Mark read", systemImage: "envelope.open") {
                Task { await board.decide(.markRead([threadID])) }
            }
            .tint(.blue)
        }
    }
}

/// Makes one call, and shows that it's under way.
private struct DecisionButton: View {
    let title: LocalizedStringKey
    let symbol: String?
    let board: ThreadBoard
    let call: DecisionCall

    init(
        _ title: LocalizedStringKey, _ symbol: String?, _ board: ThreadBoard, _ call: DecisionCall
    ) {
        (self.title, self.symbol, self.board, self.call) = (title, symbol, board, call)
    }

    var body: some View {
        Button {
            Task { await board.decide(call) }
        } label: {
            HStack(spacing: 6) {
                if board.deciding[call.threadID] == call.part {
                    ProgressView().controlSize(.mini)
                } else if let symbol {
                    Image(systemName: symbol).imageScale(.small)
                }
                Text(title)
            }
            .font(.subheadline.weight(.medium))
        }
        .buttonStyle(.bordered)
        .disabled(board.deciding[call.threadID] != nil)
    }
}
