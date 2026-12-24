import SwiftUI

/// The active server's threads as a native list, on the shelves of the Decisions
/// plugin where the server has it. On Apple Vision Pro and iPad, a thread opens
/// in a window of its own from its menu.
struct ThreadSidebar: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @Binding var selection: String?
    /// On the flat half of a folded iPhone Duo, where a search field would
    /// only take room from the threads.
    var isDesk = false
    @State private var search = ""
    @State private var prompt: ThreadPrompt?
    /// Sections and projects the person folded or opened, by themselves.
    @AppStorage("listFolds") private var folds = ListFolds()

    /// What the selection is while the inbox shows and not a thread.
    static let inbox = "inbox"

    var body: some View {
        let shelves = shelves
        List(selection: $selection) {
            if let inbox = model.board.inbox, search.isEmpty {
                Label("Decisions", systemImage: "checklist")
                    .badge(inbox.count)
                    .tag(Self.inbox)
                    .accessibilityIdentifier("decisions")
            }
            ForEach(shelves.sections) { section in
                let shelf = section.shelf
                let isOpen = isOpen(section)
                if section.isByProject {
                    // A heading over the projects, which are sections too.
                    ListSection(
                        section.title, level: .heading, folded: section.groups,
                        isOpen: shelf.folding == .never ? nil : isOpen
                    ) {}
                    if shelf.folding == .never || isOpen.wrappedValue {
                        ForEach(section.groups) { group in
                            ListSection(
                                group.name ?? "", level: .project, folded: [group],
                                isOpen: self.isOpen(group, on: shelf)
                            ) { rows(group.families, on: shelf, isUnderProject: true) }
                        }
                    }
                } else {
                    ListSection(
                        section.title, folded: section.groups,
                        isOpen: shelf.folding == .never ? nil : isOpen
                    ) { rows(section.groups.flatMap(\.families), on: shelf) }
                }
            }
        }
        .listStyle(.sidebar)
        .accessibilityIdentifier("threads")
        #if os(visionOS)
            .scrollInputBehavior(.enabled, for: .look)
        #endif
        .modifier(ThreadSearch(text: $search, isOffered: !isDesk))
        .refreshable { await model.board.refreshAll() }
        .overlay { placeholder(shelves) }
        .modifier(ThreadActionPrompts(prompt: $prompt, onRemoval: leave))
        .task { await model.board.watch() }
    }

    private func rows(
        _ families: [ThreadFamily], on shelf: ThreadShelf, isUnderProject: Bool = false
    ) -> some View {
        let rows = ThreadListRow.rows(of: families) { isOpen($0) }
        return ForEach(rows) { row in
            let thread = row.family.thread
            let next = ThreadListRow.next(after: row, in: rows)
            ThreadRow(
                row: row, showsProject: !isUnderProject && shelf != .project,
                onFold: { fold(row) }
            )
            .tag(thread.id)
            .contextMenu {
                ThreadActionItems(
                    family: row.family, link: link(to: thread),
                    openInWindow: { openInWindow(thread) }, prompt: $prompt, next: next,
                    onRemoval: { leave(thread, for: $0) })
            }
            .modifier(
                ThreadSwipeActions(family: row.family, prompt: $prompt, next: next) {
                    leave(thread, for: $0)
                })
        }
    }

    private func openInWindow(_ thread: ThreadSummary) {
        guard let reference = reference(to: thread) else { return }
        openWindow(id: WindowID.thread, value: reference)
    }

    /// The page doesn't stay on a thread archived or deleted from the list. With
    /// the plugin it goes on to the next one, to get through them all.
    private func leave(_ thread: ThreadSummary, for next: String?) {
        guard selection == thread.id else { return }
        if let next, model.board.decisions != nil {
            selection = next
        } else {
            model.requestedPage = .init(path: "/")
        }
    }

    private func reference(to thread: ThreadSummary) -> ThreadReference? {
        model.activeProfileID.map {
            ThreadReference(profileID: $0, threadID: thread.id, projectID: thread.projectID)
        }
    }

    private func link(to thread: ThreadSummary) -> URL? {
        guard let server = model.activeProfile?.serverURL, let path = reference(to: thread)?.path
        else { return nil }
        return ServerAddress.pageURL(server: server, path: path)
    }

    // MARK: - Grouping

    private func matches(_ thread: ThreadSummary) -> Bool {
        search.isEmpty || thread.title.localizedStandardContains(search)
            || thread.projectName.localizedStandardContains(search)
    }

    private var shelves: ThreadShelves {
        let board = model.board
        let projects = board.projects.map { project in
            var project = project
            project.threads.removeAll { !matches($0) }
            return project
        }
        guard let decisions = board.decisions else { return ThreadShelves(projects: projects) }
        return ThreadShelves(
            projects: projects, settled: decisions.settled.filter(matches), decisions: decisions,
            arrivals: board.arrivals, at: board.time)
    }

    // MARK: - Folding

    private func isOpen(_ section: ThreadShelves.Section) -> Binding<Bool> {
        isOpen(section.id, unless: section.shelf.folding == .folded)
    }

    /// Settled threads are for looking back, one project at a time.
    private func isOpen(_ group: ThreadShelves.Group, on shelf: ThreadShelf) -> Binding<Bool> {
        isOpen(group.id, unless: shelf == .settled)
    }

    /// Whatever is folded still shows what a search finds in it.
    private func isOpen(_ id: String, unless startsFolded: Bool) -> Binding<Bool> {
        guard search.isEmpty else { return .constant(true) }
        return Binding { folds.changed.contains(id) == startsFolded } set: { isOpen in
            if isOpen == startsFolded { folds.changed.insert(id) } else { folds.changed.remove(id) }
        }
    }

    private func isOpen(_ family: ThreadFamily) -> Bool {
        !search.isEmpty || model.board.openFamilies.contains(family.id)
    }

    private func fold(_ row: ThreadListRow) {
        guard search.isEmpty else { return }
        withAnimation { model.board.setFamily(row.id, isOpen: !row.isOpen) }
    }

    @ViewBuilder
    private func placeholder(_ shelves: ThreadShelves) -> some View {
        if model.board.threads.isEmpty, shelves.isEmpty {
            if let failure = model.board.failure {
                ContentUnavailableView(
                    "Couldn't load threads", systemImage: "wifi.exclamationmark",
                    description: Text(failure))
            } else if model.board.hasLoaded {
                ContentUnavailableView(
                    "No threads yet", systemImage: "bubble.left.and.text.bubble.right")
            } else {
                ProgressView()
            }
        } else if !search.isEmpty, shelves.isEmpty {
            ContentUnavailableView.search(text: search)
        }
    }
}

private struct ThreadSearch: ViewModifier {
    @Binding var text: String
    let isOffered: Bool

    func body(content: Content) -> some View {
        if isOffered {
            content.searchable(text: $text, prompt: "Search threads")
        } else {
            content
        }
    }
}
