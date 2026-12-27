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
    /// Goes to one of its parts.
    var onChoose: (DetailsPart) -> Void = { _ in }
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
            DetailsSummary(figures: figures, onChoose: onChoose).padding(.vertical, -4)
            if let thread {
                line(of: thread)
                waiting
                pulls(of: thread)
                family(of: thread)
            }
            changes
            SideTabRows(room: room)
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
            if let thread, let changes = facts.changes { board.news.learn(changes, of: thread) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("thread-details")
    }

    private struct Need: Equatable {
        let threadID: String?
        let environmentIDs: [String]
    }

    private var environmentIDs: [String] { thread?.environmentIDs ?? [] }

    private var figures: [ThreadFigure] {
        let conversation = shell.conversation.current
        guard let thread else {
            return [facts.changes.flatMap { .changes($0) }, conversation?.context.map { .memory($0) }]
                .compactMap(\.self)
        }
        return board.figures(
            of: thread, queue: conversation?.pending.queue?.count, changes: facts.changes,
            memory: conversation?.context)
    }

    // MARK: - Its place among the others

    @ViewBuilder
    private func line(of thread: ThreadSummary) -> some View {
        if let pace = board.paces.first(where: { $0.id == thread.id }) {
            if pace.hasLine { card(pace) }
        } else if let origin = board.origin(of: thread.id), let id = origin.threadID {
            let pace = board.paces.first { $0.id == id }
            DetailsGroup {
                DetailsRow(
                    symbol: pace == nil
                        ? ThreadOrigin.symbol : "point.3.filled.connected.trianglepath.dotted",
                    title: origin.title, detail: origin.role, action: { go(to: id) }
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
                    Text(pace.caption ?? "Nothing closed").bold()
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
            .background(Shade.paper, in: .rect(cornerRadius: DetailsShape.radius, style: .continuous))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .lightsUp(in: .rect(cornerRadius: DetailsShape.radius))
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
            .id(DetailsPart.decisions)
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
                }, threadID: thread.id
            )
            .id(DetailsPart.pulls)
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
            .id(DetailsPart.threads)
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
                        action: changes.files == 0 ? nil : { room.open(.changes) }
                    ) {
                        if changes.files > 0 {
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
            .id(DetailsPart.changes)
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
                if let context { memory(context).id(DetailsPart.memory) }
                if let loudness = facts.loudness {
                    DetailsRow(
                        symbol: loudness == .muted ? "bell.slash" : "bell", title: "Notifications",
                        action: nil
                    ) {
                        LoudnessMenu(loudness: loudness) { loudness in
                            Task { await facts.set(loudness) }
                        }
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
                ProgressView().frame(minWidth: Reach.hand, minHeight: Reach.hand)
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

/// How much a thread may be heard of.
private struct LoudnessMenu: View {
    let loudness: ThreadFacts.Loudness
    let choose: (ThreadFacts.Loudness) -> Void

    var body: some View {
        #if targetEnvironment(macCatalyst)
            // The Mac's own button for it is wider than what the inspector has left.
            Menu {
                picker.pickerStyle(.inline)
            } label: {
                HStack(spacing: 4) {
                    Text(loudness.title).lineLimit(1)
                    Image(systemName: "chevron.up.chevron.down").imageScale(.small)
                        .accessibilityHidden(true)
                }
                .foregroundStyle(Shade.link)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Notifications")
            .accessibilityValue(loudness.title)
        #else
            picker.tint(Shade.link)
        #endif
    }

    private var picker: some View {
        Picker("Notifications", selection: Binding { loudness } set: { choose($0) }) {
            ForEach(ThreadFacts.Loudness.allCases) { Text($0.title).tag($0) }
        }
        .labelsHidden()
    }
}
