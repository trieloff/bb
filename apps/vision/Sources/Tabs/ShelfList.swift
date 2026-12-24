import SwiftUI

/// All threads on the shelves of the Decisions plugin where the server has it, or
/// by project.
struct ShelfList<Placeholder: View>: View {
    @Environment(AppModel.self) private var model
    let tab: AppTab
    var search = ""
    /// Which of a shelf's families it lists.
    let lists: (ThreadFamily) -> Bool
    /// For a list without any.
    @ViewBuilder let placeholder: Placeholder
    /// Sections and projects the person folded or opened, by themselves.
    @AppStorage("listFolds") private var folds = ListFolds()

    var body: some View {
        let board = model.board
        let shelves = shelves
        let families = shelves.sections.flatMap { $0.groups.flatMap(\.families) }
        let places = ThreadLists.Places(
            threads: board.threads, coordinators: board.decisions?.coordinators ?? [:],
            entries: (board.desk.attention?.entries ?? []).sorted(by: Attention.Entry.comesBefore))
        ThreadList(tab: tab, families: families) {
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
                            ) { rows(group.families, places) }
                        }
                    }
                } else {
                    ListSection(
                        section.title, folded: section.groups,
                        isOpen: shelf.folding == .never ? nil : isOpen
                    ) { rows(section.groups.flatMap(\.families), places) }
                }
            }
        }
        .listStyle(.sidebar)
        .overlay {
            if shelves.isEmpty {
                if search.isEmpty {
                    ListStatus { placeholder }
                } else {
                    ContentUnavailableView.search(text: search)
                }
            }
        }
    }

    private func rows(_ families: [ThreadFamily], _ places: ThreadLists.Places) -> some View {
        ThreadRows(families: families, places: places, opensAll: !search.isEmpty)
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
