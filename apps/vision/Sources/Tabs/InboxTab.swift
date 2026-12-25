import SwiftUI

/// What waits for the person: a list to go through, or in a wide window the
/// list, the one in front and its thread.
struct InboxTab: View {
    @Environment(AppModel.self) private var model
    @Environment(AppPlaces.self) private var places
    let shell: WebShell
    @State private var focus = DecisionFocus()

    private var board: ThreadBoard { model.board }
    private var entries: [DecisionInbox.Entry] { board.inbox?.entries ?? [] }

    var body: some View {
        TabFrame(shell: shell, tab: .inbox, front: front) { _ in
            items
                .toolbar {
                    if let origin = places.origin {
                        ToolbarItem(placement: .topBarLeading) { BackToOrigin(thread: origin.thread) }
                    }
                }
        }
        .onChange(of: entries, initial: true) { before, now in focus.follow(before, now) }
        .onChange(of: focus.selection) { focus.show(entries) }
        .onChange(of: places.inboxFirst, initial: true) { _, first in
            focus.show(first: first?.threadID, in: entries)
        }
        .onChange(of: beside, initial: true) { _, thread in places.beside = thread }
    }

    @ViewBuilder
    private var items: some View {
        if board.inbox == nil {
            WaitingThreads(open: open)
        } else if places.isStacked {
            DecisionInboxList { open($0.id, in: $0.projectID) }
                .overlay { if board.inbox?.count == 0, board.inbox?.quiet.isEmpty == true { NothingWaits() } }
                .refreshable { await board.refreshAll() }
        } else {
            DecisionQueue(focus: focus) { open($0.id, in: $0.projectID) }
        }
    }

    private var front: InboxColumns<InboxFront> {
        InboxColumns(shell: shell) {
            InboxFront(focus: focus) { open($0.id, in: $0.projectID) }
        } openThread: {
            if let subject = focus.shown?.subject { open(subject.id, in: subject.projectID) }
        }
    }

    /// Showing an unread thread would read it off by merely going past it.
    private var beside: ThreadReference? {
        guard let entry = focus.shown, let server = model.activeProfileID else { return nil }
        if case .unread = entry { return nil }
        return ThreadReference(
            profileID: server, threadID: entry.subject.id, projectID: entry.subject.projectID)
    }

    private func open(_ threadID: String, in projectID: String) {
        guard let server = model.activeProfileID else { return }
        places.open(ThreadReference(profileID: server, threadID: threadID, projectID: projectID))
    }
}

/// The card in front.
private struct InboxFront: View {
    @Environment(AppModel.self) private var model
    let focus: DecisionFocus
    let open: (DecisionInbox.Subject) -> Void

    var body: some View {
        if model.board.inbox != nil {
            DecisionFront(focus: focus, open: open)
        } else if model.board.desk.attention?.entries.isEmpty == true {
            NothingWaits()
        }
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
        layout {
            card.frame(
                maxWidth: arrangement == .across ? size.width * 0.46 : .infinity,
                maxHeight: arrangement == .down ? size.height * 0.46 : .infinity)
            if arrangement != .alone, let thread = places.beside {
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

/// Without the Decisions plugin: the threads that ask or failed.
private struct WaitingThreads: View {
    @Environment(AppModel.self) private var model
    let open: (_ threadID: String, _ projectID: String) -> Void

    var body: some View {
        let entries = model.board.desk.attention?.entries
        List(entries ?? []) { entry in
            Button {
                open(entry.threadID, entry.projectID)
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) {
                        StateBadge(state: entry.kind == .failed ? .failed : .needsYou)
                        Text(entry.title)
                    }
                    if let project = entry.projectName {
                        Text(project).font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
        }
        .accessibilityIdentifier("waiting-threads")
        .refreshable { await model.board.refreshAll() }
        .overlay {
            if entries?.isEmpty == true {
                NothingWaits()
            } else if entries == nil {
                if let failure = model.board.failure {
                    ContentUnavailableView(
                        "Couldn't load threads", systemImage: "wifi.exclamationmark",
                        description: Text(failure))
                } else {
                    ProgressView()
                }
            }
        }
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
