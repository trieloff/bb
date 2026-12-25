import SwiftUI

/// Threads of the active server as a native list, on the shelves of the Decisions
/// plugin where the server has it. On Apple Vision Pro and iPad, a thread opens
/// in a window of its own from its menu.
struct ThreadList<Placeholder: View>: View {
    @Environment(AppModel.self) private var model
    @Environment(AppPlaces.self) private var places
    @Environment(\.openWindow) private var openWindow
    let tab: AppTab
    var search = ""
    /// Which of a shelf's families it lists.
    let lists: (ThreadFamily) -> Bool
    /// For a list without any.
    @ViewBuilder let placeholder: Placeholder
    @State private var prompt: ThreadPrompt?
    /// Sections and projects the person folded or opened, by themselves.
    @AppStorage("listFolds") private var folds = ListFolds()

    var body: some View {
        let shelves = shelves
        List(selection: selection) {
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
        .refreshable { await model.board.refreshAll() }
        .overlay { status(shelves) }
        .modifier(ThreadActionPrompts(prompt: $prompt, onRemoval: leave))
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

    /// With the thread after the list, nothing is selected in it, so tapping the
    /// one left a moment ago goes back to it. Beside the list, the one chosen there
    /// stays selected along the links that lead on from it: the system takes
    /// another selection for a reason to begin anew.
    private var selection: Binding<String?> {
        Binding {
            places.isStacked ? nil : places.path(in: tab).first?.threadID
        } set: { id in
            guard let id, let thread = model.board.thread(id), let reference = reference(to: thread)
            else { return }
            places.open(reference)
        }
    }

    private func openInWindow(_ thread: ThreadSummary) {
        guard let reference = reference(to: thread) else { return }
        openWindow(id: WindowID.thread, value: reference)
    }

    /// The page doesn't stay on a thread archived or deleted from the list. With
    /// the plugin it goes on to the next one, to get through them all.
    private func leave(_ thread: ThreadSummary, for next: String?) {
        guard places.threads[tab]?.threadID == thread.id else { return }
        if let next, model.board.decisions != nil {
            selection.wrappedValue = next
        } else {
            places.leave()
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
        guard let decisions = board.decisions else {
            return ThreadShelves(projects: projects).filter(lists)
        }
        return ThreadShelves(
            projects: projects, settled: decisions.settled.filter(matches), decisions: decisions,
            arrivals: board.arrivals, at: board.time
        ).filter(lists)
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
    private func status(_ shelves: ThreadShelves) -> some View {
        if shelves.isEmpty {
            if !search.isEmpty {
                ContentUnavailableView.search(text: search)
            } else if model.board.hasLoaded {
                placeholder
            } else if let failure = model.board.failure {
                ContentUnavailableView(
                    "Couldn't load threads", systemImage: "wifi.exclamationmark",
                    description: Text(failure))
            } else {
                ProgressView()
            }
        }
    }
}

extension ThreadShelves {
    /// Without the families that don't belong, and the headings left empty.
    func filter(_ belongs: (ThreadFamily) -> Bool) -> ThreadShelves {
        var shelves = self
        shelves.sections = sections.compactMap { section in
            let groups = section.groups.compactMap { group in
                var group = group
                group.families = group.families.filter(belongs)
                return group.families.isEmpty ? nil : group
            }
            return groups.isEmpty
                ? nil
                : Section(shelf: section.shelf, id: section.id, title: section.title, groups: groups)
        }
        return shelves
    }
}
