import SwiftUI

/// What there is to know about a thread beside its messages. It doesn't know
/// whether it stands in a column, a sheet or a popover.
struct ThreadDetails: View {
    @Environment(AppModel.self) private var model
    @Environment(AppPlaces.self) private var places
    let shell: WebShell
    /// Something in it led elsewhere, and what covers the thread may go.
    var onLeave: () -> Void = {}
    @State private var facts = ThreadFacts()
    @State private var showsAllWaiting = false
    @State private var showsAllThreads = false
    @State private var showsAllPages = false
    @State private var explainsLine = false

    private static let most = 4

    private var board: ThreadBoard { model.board }
    /// Nil for a thread of another server than the one the lists are of.
    private var thread: ThreadSummary? {
        guard shell.profile.id == model.activeProfileID else { return nil }
        return shell.thread.flatMap { board.thread($0.threadID) }
    }

    var body: some View {
        let thread = thread
        VStack(alignment: .leading, spacing: 20) {
            if let thread {
                line(of: thread)
                waiting
                pulls(of: thread)
                family(of: thread)
            }
            changes
            opening
            header
            about
            if let failure = facts.failure {
                Label(failure, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(Shade.alarming)
                    .font(.subheadline)
                    .padding(.horizontal, 14)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .task(id: Need(threadID: shell.thread?.threadID, environmentIDs: environmentIDs)) {
            guard let id = shell.thread?.threadID else { return }
            await facts.load(id, environmentIDs, model.session(for: shell.profile))
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("thread-details")
    }

    private struct Need: Equatable {
        let threadID: String?
        let environmentIDs: [String]
    }

    private var environmentIDs: [String] { thread?.environmentIDs ?? [] }

    // MARK: - Its place among the others

    @ViewBuilder
    private func line(of thread: ThreadSummary) -> some View {
        if let pace = board.paces.first(where: { $0.id == thread.id }) {
            if pace.hasLine { card(pace) }
        } else if let parent = thread.parentID.flatMap({ board.thread($0) }) {
            let pace = board.paces.first { $0.id == parent.id }
            DetailsGroup {
                DetailsRow(
                    symbol: pace == nil
                        ? "arrow.turn.left.up" : "point.3.filled.connected.trianglepath.dotted",
                    title: parent.title.withoutCoordinator,
                    detail: thread.isFork
                        ? "This thread was forked from it"
                        : pace == nil ? "Started this thread" : "Looks after this thread",
                    action: { go(to: parent.id) }
                ) {
                    if let pace, pace.hasLine {
                        PaceLine(pace: pace, width: 1.8, mark: 0, saysTime: false)
                            .frame(width: 70, height: 24)
                    } else {
                        DetailsChevron()
                    }
                }
            }
        }
    }

    private func card(_ pace: Pace) -> some View {
        Button { withAnimation { explainsLine.toggle() } } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(pace.caption ?? "Nothing closed").fontWeight(.semibold)
                    Spacer(minLength: 8)
                    Text("14 days").foregroundStyle(Shade.softWords)
                }
                PaceLine(pace: pace, width: 2.2, margin: 10).frame(height: 46)
                    .accessibilityHidden(true)
                if explainsLine {
                    Text(Pace.explanation).font(.footnote).foregroundStyle(Shade.softWords)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(14)
            .background(Shade.paper, in: .rect(cornerRadius: 20, style: .continuous))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .lightsUp(in: .rect(cornerRadius: 20))
        .accessibilityHint(Pace.explanation)
    }

    @ViewBuilder
    private var waiting: some View {
        let entries = shell.waiting
        if !entries.isEmpty {
            DetailsGroup(title: "Open decisions", count: entries.count) {
                ForEach(showsAllWaiting ? entries : Array(entries.prefix(Self.most))) { entry in
                    DetailsRow(
                        symbol: entry.kind.symbol, tint: entry.kind.shade,
                        title: entry.short ?? entry.text,
                        detail: entry.threadID == shell.thread?.threadID ? nil : entry.title
                    ) {
                        onLeave()
                        shell.show(entry)
                    }
                }
                if entries.count > Self.most {
                    DetailsMore(count: entries.count - Self.most, isOpen: $showsAllWaiting)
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
                }, threadID: thread.id)
        }
    }

    @ViewBuilder
    private func family(of thread: ThreadSummary) -> some View {
        let threads = board.descendants(of: thread.id)
        if !threads.isEmpty {
            DetailsGroup(title: "Threads", count: threads.count) {
                ForEach(showsAllThreads ? threads : Array(threads.prefix(Self.most))) { member in
                    TimelineView(.everyMinute) { time in
                        DetailsRow(
                            symbol: member.state.detailsSymbol, tint: member.state.detailsShade,
                            title: member.title,
                            detail: member.state == .running
                                ? member.state.label
                                : "\(member.state.label), \(member.updatedAt.age(at: time.date))"
                        ) { go(to: member.id) }
                    }
                }
                if threads.count > Self.most {
                    DetailsMore(count: threads.count - Self.most, isOpen: $showsAllThreads)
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
        if facts.changes != nil || !pages.isEmpty {
            DetailsGroup(title: "Changes") {
                if let changes = facts.changes {
                    DetailsRow(
                        symbol: "plus.forwardslash.minus",
                        title: changes.files == 0
                            ? "No changes" : changes.files == 1 ? "1 file" : "\(changes.files) files",
                        action: changes.files == 0 ? nil : { openInPage(.changes) }
                    ) {
                        if changes.files > 0 {
                            HStack(spacing: 8) {
                                Text("+\(changes.insertions)").foregroundStyle(Shade.pullOpen)
                                Text("−\(changes.deletions)").foregroundStyle(Shade.alarming)
                                DetailsChevron()
                            }
                            .font(.subheadline.weight(.semibold))
                            .monospacedDigit()
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(
                                "\(changes.insertions) lines added, \(changes.deletions) removed")
                        }
                    }
                }
                if !pages.isEmpty {
                    DetailsRow(
                        symbol: "photo.on.rectangle.angled", title: "Pages and pictures",
                        action: { withAnimation { showsAllPages.toggle() } }
                    ) {
                        HStack(spacing: 8) {
                            Text(pages.count, format: .number).monospacedDigit()
                                .foregroundStyle(Shade.softWords)
                            DetailsChevron().rotationEffect(.degrees(showsAllPages ? 90 : 0))
                        }
                    }
                    .accessibilityValue(showsAllPages ? "Expanded" : "Collapsed")
                    if showsAllPages {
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

    // MARK: - What opens beside it

    private var opening: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Open")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Shade.softWords)
                .padding(.horizontal, 14)
                .accessibilityAddTraits(.isHeader)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), spacing: 8)], spacing: 8) {
                ForEach(PagePanel.offered(plugins: shell.conversation.current?.plugins ?? [])) { panel in
                    Button { openInPage(panel) } label: {
                        VStack(spacing: 6) {
                            Image(systemName: panel.symbol).font(.title3).foregroundStyle(Shade.link)
                            Text(panel.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                                .minimumScaleFactor(0.7)
                        }
                        .padding(.horizontal, 6)
                        .frame(maxWidth: .infinity, minHeight: 66)
                        .background(Shade.paper, in: .rect(cornerRadius: 16, style: .continuous))
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .lightsUp(in: .rect(cornerRadius: 16))
                    .accessibilityIdentifier("open-\(panel.rawValue)")
                }
            }
        }
    }

    /// What else the page has over the thread, and its right panel as it was.
    @ViewBuilder
    private var header: some View {
        if let header = shell.toolbar.header, header.panel != nil || !header.items.isEmpty {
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
                if let panel = header.panel {
                    DetailsRow(
                        symbol: "sidebar.trailing",
                        title: panel.isOpen ? "Hide right panel" : "Show right panel",
                        action: { if panel.isOpen { hidePanel() } else { openInPage(nil) } }
                    ) { EmptyView() }
                }
            }
        }
    }

    private func openInPage(_ panel: PagePanel?) {
        onLeave()
        Task {
            let isOpen = await places.openPanel { await shell.open(panel, isWidening: $0) }
            if !isOpen, let panel {
                shell.conversation.current?.say("\(panel.title) isn’t offered here.")
            }
        }
    }

    private func hidePanel() {
        shell.togglePanel()
        onLeave()
    }

    // MARK: - How it's set up

    @ViewBuilder
    private var about: some View {
        let context = shell.conversation.current?.context
        let modelName = shell.composer.modelName
        if facts.machine != nil || context != nil || modelName != nil || facts.loudness != nil {
            DetailsGroup(title: "About") {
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
                        Picker(
                            "Notifications",
                            selection: Binding {
                                loudness
                            } set: { loudness in
                                Task { await facts.set(loudness) }
                            }
                        ) {
                            ForEach(ThreadFacts.Loudness.allCases) { Text($0.title).tag($0) }
                        }
                        .labelsHidden()
                        .tint(Shade.link)
                    }
                }
            }
        }
    }

    private func memory(_ usage: ContextUsage) -> some View {
        DetailsRow(
            symbol: "gauge.with.dots.needle.50percent",
            title: "Memory \(usage.share.formatted(.percent.precision(.fractionLength(0)))) full",
            action: nil
        ) {
            if facts.isCompacting {
                ProgressView().frame(minWidth: 44, minHeight: 44)
            } else {
                Button("Compact") { Task { await facts.compact() } }
                    .buttonStyle(AttentionButtonStyle(tone: .plain))
                    .disabled(thread?.state == .running)
                    .opacity(thread?.state == .running ? 0.5 : 1)
            }
        }
    }
}

extension ThreadSummary.State {
    fileprivate var detailsSymbol: String {
        switch self {
        case .needsYou: "questionmark.circle.fill"
        case .failed: "exclamationmark.triangle.fill"
        case .running: "circle.dotted"
        case .unread: "circle.inset.filled"
        case .idle: "bubble.left.and.text.bubble.right"
        }
    }

    fileprivate var detailsShade: Shade {
        switch self {
        case .needsYou: .asking
        case .failed: .alarming
        case .running: .going
        case .unread: .link
        case .idle: .softWords
        }
    }
}

extension PageComposer {
    /// The model the message box names, which is changed there.
    var modelName: String? {
        guard let state else { return nil }
        let controls = state.controls + (state.footer.map { $0.leading + $0.trailing } ?? [])
        return controls.first { $0.title == "Provider, model and reasoning" }?.label
    }
}
