import SwiftUI

/// One thing found, with the words that were looked for marked in it.
struct FindingRow: View {
    let finding: Finding
    let shell: WebShell

    var body: some View {
        switch finding {
        case .project(let id, let title, _): FoundProject(id: id, title: title, shell: shell)
        case .thread(let thread, let title):
            FoundThread(thread: thread, title: title)
                .modifier(WithTile(thread: thread))
                .modifier(FoundThreadActions(thread: thread))
                .edge(ofThread: thread.id, named: thread.title, inList: true)
        case .message(let thread, let hit):
            FoundMessage(thread: thread, hit: hit)
                .modifier(WithTile(thread: thread))
                .modifier(FoundThreadActions(thread: thread))
                .edge(ofThread: thread.id, named: thread.title, inList: true)
        case .work(let item, let title): FoundWork(item: item, title: title, shell: shell)
        case .file(let hit): FoundFile(hit: hit)
        }
    }
}

/// As it stands in Projects, with the menu it has there.
private struct FoundProject: View {
    @Environment(AppModel.self) private var model
    let id: String
    let title: MarkedText
    let shell: WebShell

    var body: some View {
        let board = model.board
        if let project = board.projects.first(where: { $0.id == id }) {
            let coordinator = board.coordinator(ofProject: id)
            let row = ProjectRow(
                project: project, title: title, colours: coordinator.map(board.colours),
                pulls: board.openPulls(in: project),
                isArchived: board.decisions?.projects[id]?.isArchived == true)
            if let coordinator {
                row.modifier(FoundThreadActions(thread: coordinator))
            } else {
                row.contextMenu { ProjectMenu(project: project, shell: shell) }
            }
        }
    }
}

/// Has the thread's picture before it.
private struct WithTile: ViewModifier {
    @Environment(\.dynamicTypeSize) private var typeSize
    let thread: ThreadSummary

    func body(content: Content) -> some View {
        HStack(spacing: 12) {
            if !typeSize.isAccessibilitySize {
                StandingTile(thread: thread, isQuiet: true)
            }
            content.alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
        }
        .marksNews(thread.isUnread && thread.archivedAt == nil)
    }
}

private struct FoundThreadActions: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(\.threadHand) private var hand
    @Environment(\.threadLinks) private var links
    let thread: ThreadSummary

    func body(content: Content) -> some View {
        content
            .contextMenu {
                if let hand, let links {
                    ThreadMenu(
                        family: family, hand: hand, link: links.link(thread),
                        openInWindow: { links.openInWindow(thread) }, select: nil, next: { nil })
                }
            }
            .modifier(ThreadSwipeActions(family: family, hand: hand) { nil })
            .readiesThread(thread.id)
    }

    private var family: ThreadFamily {
        let shelf =
            thread.archivedAt != nil
            ? .settled
            : model.board.decisions.map { ThreadShelves.shelf(of: thread, $0, at: model.board.time) }
                ?? .now
        return ThreadFamily(thread, on: shelf)
    }
}

private struct FoundThread: View {
    @Environment(AppModel.self) private var model
    let thread: ThreadSummary
    let title: MarkedText

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Dated(time: thread.time(at: model.board.time)) {
                Text(title.attributed)
                    .bold(thread.isUnread && thread.archivedAt == nil)
                    .accessibilityLabel(
                        [
                            model.board.standing(of: thread).spokenWaiting,
                            thread.isUnread && thread.archivedAt == nil ? NewsSign.spoken : nil,
                            String(title.attributed.characters),
                        ].compactMap(\.self).joined(separator: ", "))
                    .lineLimit(2)
            }
            ViewThatFits(in: .horizontal) {
                line(showsStatus: true)
                line(showsStatus: false)
            }
            .font(.subheadline)
            .foregroundStyle(Shade.softWords.inRow)
        }
        .accessibilityElement(children: .combine)
    }

    private func line(showsStatus: Bool) -> some View {
        HStack(spacing: 8) {
            if model.board.decisions?.coordinators[thread.id] != nil {
                Image(systemName: Coordinator.symbol)
                    .imageScale(.small)
                    .accessibilityLabel("Coordinator")
            }
            if let place = model.board.place(of: thread) { Text(place).lineLimit(1) }
            ForEach(model.board.pullRequests(of: thread)) { pull in
                PullRequestBadge(pull: pull, showsStatus: showsStatus).layoutPriority(1)
            }
        }
    }
}

private struct FoundMessage: View {
    @Environment(AppModel.self) private var model
    let thread: ThreadSummary
    let hit: MessageHit

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Dated(time: thread.time(at: model.board.time)) {
                Text(thread.title).lineLimit(1)
            }
            // Enough to see what it's about, with the words found among it.
            Text(hit.text.beginning(before: 30).attributed)
                .font(.subheadline)
                .foregroundStyle(Shade.softWords.inRow)
                .lineLimit(3)
                .accessibilityLabel(Text("\(author): \(Text(hit.text.attributed))"))
        }
        .accessibilityElement(children: .combine)
    }

    private var author: String {
        switch hit.author {
        case .person: "You wrote"
        case .agent: "The agent wrote"
        case .system: "bb wrote"
        }
    }
}

private struct FoundWork: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    let item: WorkHit
    let title: MarkedText
    let shell: WebShell

    private var thread: ThreadSummary? { item.threadId.flatMap(model.board.thread) }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Dated(time: item.date?.when(from: model.board.time)) { Text(title.attributed).lineLimit(2) }
            HStack(spacing: 8) {
                WorkBadge(item: item).layoutPriority(1)
                if let thread {
                    Text(thread.title).foregroundStyle(model.board.colours(of: thread).ink.inRow).lineLimit(1)
                } else {
                    Text(item.repo).foregroundStyle(Shade.softWords.inRow).lineLimit(1)
                }
            }
            .font(.subheadline)
        }
        .accessibilityElement(children: .combine)
        .accessibilityHint(thread == nil ? "Opens GitHub" : "Opens its thread")
        .contextMenu {
            Button("Open on GitHub", systemImage: "arrow.up.right.square") { openURL(item.url) }
            Button("Copy link", systemImage: "link") { UIPasteboard.general.url = item.url }
            PassingItems(
                parcel: Parcel(
                    "#\(item.number) \(item.title)", page: item.url, threadID: nil, projectID: thread?.projectID),
                shell: shell)
        }
    }
}

/// The number, how it stands and how its checks went.
private struct WorkBadge: View {
    let item: WorkHit

    var body: some View {
        HStack(spacing: 6) {
            HStack(spacing: 2) {
                Image(sign: item.sign.symbol)
                Text(verbatim: "#\(item.number)").monospacedDigit()
            }
            .foregroundStyle(item.sign.shade.inRow)
            if let checks = item.checksSign { ChecksBadge(sign: checks) }
        }
        .lineLimit(1)
        .accessibilityElement()
        .accessibilityLabel(
            [
                "\(item.kind == .pull ? "Pull request" : "Issue") \(item.number)",
                item.sign.spoken, item.checksSign?.spoken,
            ].compactMap(\.self).joined(separator: ", "))
    }
}

private struct FoundFile: View {
    let hit: FileHit

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "document").foregroundStyle(.secondary).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(hit.name.attributed).lineLimit(1).truncationMode(.middle)
                HStack(spacing: 8) {
                    Text(hit.place.projectName).lineLimit(1).layoutPriority(1)
                    if let folder = hit.folder {
                        Text(folder.attributed).lineLimit(1).truncationMode(.head)
                    }
                }
                .font(.subheadline)
                .foregroundStyle(Shade.softWords.inRow)
            }
        }
        .accessibilityElement(children: .combine)
        .contextMenu {
            Button("Copy path", systemImage: "document.on.document") { UIPasteboard.general.string = hit.path }
        }
    }
}

/// Something with a date at the end of its first line, or below it where the
/// letters are large.
private struct Dated<Title: View>: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    let time: String?
    @ViewBuilder let title: Title

    var body: some View {
        let layout =
            typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 3))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))
        layout {
            title.frame(maxWidth: .infinity, alignment: .leading)
            if let time {
                Text(time)
                    .font(.subheadline)
                    .monospacedDigit()
                    .foregroundStyle(Shade.softWords.inRow)
                    .fixedSize()
            }
        }
    }
}

extension ThreadBoard {
    /// Where a thread belongs, in a few words: the coordinator it works for, or
    /// else its project.
    func place(of thread: ThreadSummary) -> String? {
        if let parent = thread.familyID, decisions?.coordinators[parent] != nil,
            let coordinator = self.thread(parent)
        {
            return coordinator.title
        }
        return thread.projectName.isEmpty ? nil : thread.projectName
    }

    /// Asks the server the board is about; nil without one.
    var sending: Searcher.Send? {
        guard let session else { return nil }
        return { request in try await Self.send(request, session) }
    }
}
