import SwiftUI

/// All that waits for the person, to deal with one after the other: in one list,
/// or in a wide window as in Mail.
struct DecisionInboxView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Opens the thread an entry is about.
    let open: (DecisionInbox.Subject) -> Void
    /// The entry in view where there's room for one beside the others.
    @State private var selection: DecisionInbox.Entry.ID?

    private var board: ThreadBoard { model.board }

    var body: some View {
        GeometryReader { proxy in
            if proxy.size.width >= (typeSize.isAccessibilitySize ? 1000 : 700) {
                DecisionColumns(width: proxy.size.width, selection: $selection, open: open)
            } else {
                DecisionInboxList(open: open)
            }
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
                NothingWaits()
            }
        } else {
            ProgressView()
        }
    }
}

struct NothingWaits: View {
    var body: some View {
        ContentUnavailableView(
            "Nothing needs you", systemImage: "checkmark.circle",
            description: Text("Questions, decisions and unread answers show up here."))
    }
}

/// The same below the message box for a new thread, in the place the page has
/// for it.
struct HomeLayer: View {
    let shell: WebShell
    private static let fade = 16.0
    private static let gap = 8.0

    var body: some View {
        if let place = shell.home {
            GeometryReader { proxy in
                let inset = ConversationLayer.inset(proxy)
                // On a phone the message box is at the bottom, and the list above it.
                let isAbove = place.maxY < inset + proxy.size.height + proxy.safeAreaInsets.bottom - 1
                DecisionInboxList(open: open, rowBackground: Self.rowBackground)
                    .scrollContentBackground(.hidden)
                    .contentMargins(.horizontal, 0, for: .scrollContent)
                    .contentMargins(isAbove ? .vertical : .top, Self.fade, for: .scrollContent)
                    .mask { mask(endsAbove: isAbove) }
                    .frame(
                        width: place.width,
                        height: isAbove ? max(0, place.maxY - Self.gap - max(inset, place.minY)) : nil)
                    .padding(.leading, place.minX)
                    .padding(.top, max(0, place.minY - inset))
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

    private func mask(endsAbove: Bool) -> some View {
        VStack(spacing: 0) {
            LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom)
                .frame(height: Self.fade)
            Color.black
            if endsAbove {
                LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                    .frame(height: Self.fade)
            }
        }
        .ignoresSafeArea(edges: endsAbove ? [] : .all)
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
        ForEach(inbox.groups) { group in
            if group.kind == .cards {
                ForEach(inbox.cards, id: \.subject.id) { card in
                    Section {
                        row(.card(card))
                        DecisionCardItems(board: board, card: card) { request = $0 }
                    } header: {
                        if card.subject == inbox.cards.first?.subject { Text(group.title) }
                    }
                }
            } else {
                Section {
                    ForEach(group.entries) { row($0) }
                } header: {
                    DecisionGroupTitle(board: board, group: group)
                }
            }
        }
        if !inbox.quiet.isEmpty {
            Section { QuietTurns(board: board, turns: inbox.quiet) }
        }
    }

    /// The thread it is about, which opens it, and what to do below.
    private func row(_ entry: DecisionInbox.Entry) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Button {
                open(entry.subject)
            } label: {
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(entry.subject.title).font(.headline).multilineTextAlignment(.leading)
                        TimelineView(.everyMinute) { context in
                            Text(entry.subject.caption(at: context.date))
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
            note(on: entry)
            if case .card = entry {
            } else {
                DecisionControls(board: board, entry: entry, open: open) { request = $0 }
            }
        }
        .padding(.vertical, 6)
        .offersDecisionActions(DecisionActions(board: board, entry: entry), open: open)
    }

    @ViewBuilder
    private func note(on entry: DecisionInbox.Entry) -> some View {
        switch entry {
        case .failure(let failure): note(failure.account)
        case .inquiry: EmptyView()
        case .approval(let approval):
            note("Waiting for your approval\(approval.detail == nil ? "." : ":")")
            if let detail = approval.detail {
                Text(detail).font(.footnote.monospaced()).lineLimit(6)
            }
        case .card(let card): note(card.summary)
        case .stalled(let turn), .unread(let turn): note(turn.excerpt, lines: 3)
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
}

/// What a group's entries have in common, and what can be done about them all.
struct DecisionGroupTitle: View {
    let board: ThreadBoard
    let group: DecisionInbox.Group

    var body: some View {
        if group.kind == .unread {
            HStack {
                Text(group.title)
                Spacer()
                ReadAllButton(
                    title: "Mark all read", board: board, threadIDs: group.entries.map(\.subject.id)
                )
                .font(.footnote)
                .textCase(nil)
            }
        } else {
            Text(group.title)
        }
    }
}
