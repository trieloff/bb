import SwiftUI

/// What there is to know about a thread beside its messages. It doesn't know
/// whether it stands in a column, a sheet or a popover.
struct ThreadDetails: View {
    @Environment(AppModel.self) private var model
    @Environment(AppPlaces.self) private var places
    let shell: WebShell
    let room: SideRoom
    /// Something in it led elsewhere, and what covers the thread may go.
    var onLeave: () -> Void = {}
    @State private var facts = ThreadFacts()
    @State private var showsAllDecisions = false
    @State private var showsAllForYou = false
    @State private var showsAllWorkers = false
    @State private var showsAllForks = false
    @State private var showsCommits = false
    /// What `SideRoom.seeksPages` goes to.
    static let pages = "pages"

    private static let most = 4

    private var board: ThreadBoard { model.board }
    /// Nil for a thread of another server than the one the lists are of.
    private var thread: ThreadSummary? {
        guard shell.profile.id == model.activeProfileID else { return nil }
        return shell.thread.flatMap { board.thread($0.threadID) }
    }

    var body: some View {
        let thread = thread
        let traces = shell.conversation.current?.serverTraces ?? ServerTraces()
        VStack(alignment: .leading, spacing: 20) {
            if let thread {
                waiting
                pulls(of: thread)
                family(of: thread)
                DetailsAutomations(thread: thread, room: room)
            }
            let servers = traces.servers(among: facts.servers, on: room.place.hostID)
            if !servers.isEmpty { DetailsServers(servers: servers, shell: shell, onLeave: onLeave) }
            changes
            SideTabRows(room: room, pane: .details)
            header
            about
            if let failure = facts.failure {
                Label(failure, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(Shade.alarming)
                    .font(.subheadline)
                    .padding(.horizontal, 14)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .followsAutomations(of: thread)
        .task(id: Need(threadID: shell.thread?.threadID, environmentIDs: environmentIDs)) {
            guard let id = shell.thread?.threadID else { return }
            await facts.load(id, environmentIDs, model.session(for: shell.profile))
            if let thread, let changes = facts.changes { board.news.learn(changes, of: thread) }
        }
        // Once more when the agent is done, as it may have stopped one.
        .task(id: ServerNeed(traces: traces, isRunning: thread?.state == .running)) {
            guard !traces.isEmpty else { return }
            await facts.loadServers(model.session(for: shell.profile))
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("thread-details")
    }

    private struct Need: Equatable {
        let threadID: String?
        let environmentIDs: [String]
    }

    private struct ServerNeed: Equatable {
        let traces: ServerTraces
        let isRunning: Bool
    }

    private var environmentIDs: [String] { thread?.environmentIDs ?? [] }

    // MARK: - What belongs to it

    @ViewBuilder
    private var waiting: some View {
        let entries = shell.waiting
        waiting("Decisions", entries.filter { $0.kind != .loose }, showsAll: $showsAllDecisions)
        waiting(Word.forYou, entries.filter { $0.kind == .loose }, showsAll: $showsAllForYou)
    }

    @ViewBuilder
    private func waiting(_ title: String, _ entries: [Attention.Entry], showsAll: Binding<Bool>) -> some View {
        if !entries.isEmpty {
            DetailsGroup(title: title, count: entries.count) {
                ForEach(showsAll.wrappedValue ? entries : Array(entries.prefix(Self.most))) { entry in
                    let isOwn = entry.threadID == shell.thread?.threadID
                    DetailsRow(
                        symbol: entry.kind.symbol, tint: entry.kind.shade,
                        thread: isOwn ? nil : board.anyThread(entry.threadID),
                        sign: TileSign(symbol: entry.kind.symbol, shade: entry.kind.shade), edge: board.colours(of: entry),
                        title: entry.short ?? entry.text, detail: isOwn ? nil : entry.title
                    ) {
                        onLeave()
                        shell.show(entry)
                    }
                }
                if entries.count > Self.most {
                    DetailsMore(count: entries.count - Self.most, isOpen: showsAll)
                }
            }
        }
    }

    @ViewBuilder
    private func pulls(of thread: ThreadSummary) -> some View {
        let pulls = board.familyPulls(of: thread)
        if !pulls.isEmpty {
            DetailsPulls(
                facts: facts, pulls: pulls,
                onFix: { entry in
                    onLeave()
                    let pull = entry.pull
                    shell.composer.suggest(
                        pull.attention == "conflicts" && pull.checks.state != "failing"
                            ? "Resolve the conflicts of pull request #\(pull.number)."
                            : "Fix the failing checks of pull request #\(pull.number).")
                }, threadID: thread.id, shell: shell, onLeave: onLeave
            )
        }
    }

    @ViewBuilder
    private func family(of thread: ThreadSummary) -> some View {
        let agents = shell.conversation.current?.work.part(.agents).flatMap(\.items) ?? []
        members(Word.workers, board.descendants(of: thread.id), and: agents, isOpen: $showsAllWorkers)
        members("Forks", facts.forks.compactMap(board.thread), isOpen: $showsAllForks)
    }

    /// - Parameter agents: those inside of the thread. They're at work, so they come first.
    @ViewBuilder
    private func members(
        _ title: String, _ threads: [ThreadSummary], and agents: [ActiveWork.Item] = [],
        isOpen: Binding<Bool>
    ) -> some View {
        let count = agents.count + threads.count
        if count > 0 {
            DetailsGroup(title: title, count: count) {
                ForEach(isOpen.wrappedValue ? agents : Array(agents.prefix(Self.most))) { agent in
                    let title = agent.title.map(board.told) ?? "Worker"
                    DetailsRow(
                        symbol: AppTab.work.symbol, tint: .going, title: title,
                        spoken: "\(title), \(Word.working)", action: nil
                    ) { EmptyView() }
                }
                ForEach(isOpen.wrappedValue ? threads : Array(threads.prefix(max(0, Self.most - agents.count)))) { member in
                    TimelineView(.everyMinute) { time in
                        let how = board.standing(of: member)
                        let age = member.time(at: time.date)
                        let standing = [
                            member.isUnread && !how.isNews ? NewsSign.spoken : nil, how.spoken, age,
                        ].compactMap(\.self).joined(separator: ", ")
                        DetailsRow(
                            thread: member, edge: board.colours(of: member), isNew: member.isUnread, title: member.title,
                            detail: [how.word, age].compactMap(\.self).joined(separator: ", ").nonEmpty,
                            spoken: "\(member.title), \(standing)"
                        ) { go(to: member.id) }
                    }
                    .readiesThread(member.id)
                }
                if count > Self.most {
                    DetailsMore(count: count - Self.most, isOpen: isOpen)
                }
            }
        }
    }

    private func go(to id: String) {
        guard let other = board.thread(id) else { return }
        onLeave()
        places.follow(
            ThreadReference(
                profileID: shell.profile.id, threadID: id, projectID: other.projectID))
    }

    // MARK: - What came of it

    @ViewBuilder
    private var changes: some View {
        let pages = shell.conversation.current?.showpieces ?? []
        let changes = facts.changes.flatMap { $0.files > 0 ? $0 : nil }
        if changes != nil || !facts.commits.isEmpty || !pages.isEmpty {
            DetailsGroup(title: "Changes") {
                if let changes {
                    DetailsRow(
                        symbol: "plus.forwardslash.minus",
                        title: changes.files == 1 ? "1 file" : "\(changes.files) files",
                        action: { room.open(.changes) }
                    ) {
                        HStack(spacing: 8) {
                            Text("+\(changes.insertions)").foregroundStyle(Shade.pullOpen)
                            Text("−\(changes.deletions)").foregroundStyle(Shade.alarming)
                            DetailsChevron()
                        }
                        .font(.subheadline.bold())
                        .monospacedDigit()
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(
                            "\(changes.insertions) lines added, \(changes.deletions) removed")
                    }
                }
                if !facts.commits.isEmpty { commits(facts.commits) }
                if !pages.isEmpty {
                    DetailsRow(
                        symbol: "photo.on.rectangle.angled", title: "Pages and pictures",
                        action: { withAnimation(.unlessStill()) { room.showsPages.toggle() } }
                    ) {
                        HStack(spacing: 8) {
                            Text(pages.count, format: .number).monospacedDigit()
                                .foregroundStyle(Shade.softWords)
                            DetailsChevron().rotationEffect(.degrees(room.showsPages ? 90 : 0))
                        }
                    }
                    .accessibilityValue(room.showsPages ? "Expanded" : "Collapsed")
                    .id(Self.pages)
                    if room.showsPages {
                        ForEach(pages) { page in
                            DetailsRow(symbol: page.symbol, title: page.title) {
                                onLeave()
                                shell.conversation.current?.look(at: page.entryID, isMessage: true)
                            }
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func commits(_ commits: [ThreadFacts.Commit]) -> some View {
        DetailsRow(
            symbol: "point.3.connected.trianglepath.dotted", title: "Commits",
            action: { withAnimation(.unlessStill()) { showsCommits.toggle() } }
        ) {
            HStack(spacing: 8) {
                Text(commits.count, format: .number).monospacedDigit().foregroundStyle(Shade.softWords)
                DetailsChevron().rotationEffect(.degrees(showsCommits ? 90 : 0))
            }
        }
        .accessibilityValue(showsCommits ? "Expanded" : "Collapsed")
        if showsCommits {
            ForEach(commits) { commit in
                TimelineView(.everyMinute) { time in
                    let age = Date(milliseconds: commit.authoredAt).when(from: time.date)
                    DetailsRow(
                        symbol: "circle", title: commit.subject, detail: "\(commit.shortSha), \(age)",
                        action: nil
                    ) { EmptyView() }
                }
                .contextMenu {
                    Button("Copy SHA", systemImage: "doc.on.doc") {
                        UIPasteboard.general.string = commit.sha
                    }
                    PassingItems(
                        parcel: Parcel("\(commit.shortSha) \(commit.subject)", in: shell.thread), shell: shell,
                        open: onLeave)
                }
            }
        }
    }

    /// What else the page has over the thread.
    @ViewBuilder
    private var header: some View {
        if let header = shell.toolbar.header, !header.items.isEmpty {
            DetailsGroup {
                ForEach(header.items) { item in
                    AnchoredButton { frame in
                        shell.pressHeader(item, at: frame)
                    } label: {
                        DetailsRow(symbol: item.image, title: item.title, action: nil) {
                            DetailsChevron()
                        }
                    }
                    .buttonStyle(.plain)
                    .lightsUp(in: .rect(cornerRadius: 16))
                    .disabled(item.isDisabled)
                }
            }
        }
    }

    // MARK: - How it's set up

    @ViewBuilder
    private var about: some View {
        let context = shell.conversation.current?.context
        let modelName = shell.composer.options?.modelTitle
        if facts.machine != nil || context != nil || modelName != nil || facts.loudness != nil
            || facts.parentNews != nil
        {
            DetailsGroup {
                if let machine = facts.machine {
                    DetailsRow(
                        symbol: "desktopcomputer", title: machine.name, detail: machine.place,
                        action: nil
                    ) {
                        if !machine.isConnected {
                            Text("Offline").font(.subheadline).foregroundStyle(Shade.alarming)
                        }
                    }
                }
                if let modelName {
                    DetailsRow(symbol: "brain", title: modelName, action: nil) { EmptyView() }
                }
                if let context { memory(context) }
                if let loudness = facts.loudness {
                    DetailsRow(
                        symbol: loudness == .muted ? "bell.slash" : "bell", title: "Notifications",
                        action: nil
                    ) {
                        ChoiceMenu(name: "Notifications", choice: loudness, title: \.title) { loudness in
                            Task { await facts.set(loudness) }
                        }
                    }
                }
                if let news = facts.parentNews {
                    DetailsRow(symbol: "megaphone", title: "Notify parent", action: nil) {
                        ChoiceMenu(name: "Notify parent", choice: news, title: \.title) { news in
                            Task { await facts.set(news) }
                        }
                    }
                }
            }
        }
    }

    private func memory(_ usage: ContextUsage) -> some View {
        let share = usage.share.formatted(.percent.precision(.fractionLength(0)))
        return DetailsRow(
            symbol: "memorychip", title: "Memory \(share)", spoken: "Memory \(share) full",
            action: nil
        ) {
            if facts.isCompacting {
                ProgressView().frame(minWidth: Reach.hand, minHeight: Reach.hand)
            } else {
                Button("Compact") { Task { await facts.compact() } }
                    .buttonStyle(.onDetailsRow)
                    .disabled(thread?.state == .running)
                    .opacity(thread?.state == .running ? 0.5 : 1)
            }
        }
    }
}

/// One of a few, at the end of a row.
private struct ChoiceMenu<Choice: CaseIterable & Hashable & Identifiable>: View
where Choice.AllCases: RandomAccessCollection {
    /// What the row calls it.
    let name: String
    let choice: Choice
    let title: (Choice) -> String
    let choose: (Choice) -> Void

    var body: some View {
        #if targetEnvironment(macCatalyst)
            // The Mac's own button for it is wider than what the inspector has left.
            Menu {
                picker.pickerStyle(.inline)
            } label: {
                HStack(spacing: 4) {
                    Text(title(choice)).lineLimit(1)
                    Image(systemName: "chevron.up.chevron.down").imageScale(.small)
                        .accessibilityHidden(true)
                }
                .foregroundStyle(Shade.link)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(name)
            .accessibilityValue(title(choice))
        #else
            picker.tint(Shade.link)
        #endif
    }

    private var picker: some View {
        Picker(name, selection: Binding { choice } set: { choose($0) }) {
            ForEach(Choice.allCases) { Text(title($0)).tag($0) }
        }
        .labelsHidden()
    }
}
