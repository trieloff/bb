import Foundation

/// A project no coordinator's row stands for.
struct ProjectListItem: Identifiable, Equatable, Sendable {
    let project: ProjectSummary
    /// The one that looks after it, along with others.
    var coordinator: ThreadSummary?

    var id: String { project.id }
}

extension ProjectListItem {
    /// All projects but those a coordinator's row stands for already: the only one
    /// it looks after, or else the one it's in.
    static func items(
        _ projects: [ProjectSummary], coordinators: [String: Coordinator], by order: CoordinatorOrder
    ) -> [ProjectListItem] {
        var shown: Set<String> = []
        var owners: [String: ThreadSummary] = [:]
        let threads = projects.flatMap(\.threads).filter { coordinators[$0.id] != nil }
        for thread in threads.sorted(by: { $0.id < $1.id }) {
            let all = coordinators[thread.id]?.projectIDs ?? [thread.projectID]
            shown.insert(all.count == 1 ? all[0] : thread.projectID)
            for id in all where owners[id] == nil { owners[id] = thread }
        }
        let items = projects.filter { !$0.isPersonal && !shown.contains($0.id) }
            .map { ProjectListItem(project: $0, coordinator: owners[$0.id]) }
        guard order != .name else {
            return items.sorted {
                $0.project.name.localizedStandardCompare($1.project.name) == .orderedAscending
            }
        }
        return items.map { ($0.project.usedAt, $0) }
            .sorted { ($0.0, $1.1.id) > ($1.0, $0.1.id) }.map(\.1)
    }
}
