import Foundation

/// A project no coordinator's row stands for.
struct ProjectListItem: Identifiable, Equatable, Sendable {
    let project: ProjectSummary
    /// The one that looks after it, along with others.
    var coordinator: ThreadSummary?

    var id: String { project.id }
}

extension Coordinator {
    /// The project its row stands for: the only one it looks after, or else its own.
    func projectID(of thread: ThreadSummary) -> String {
        projectIDs.flatMap { $0.count == 1 ? $0[0] : nil } ?? thread.projectID
    }
}

extension Sequence {
    /// From A to Z as a person sorts, with "2" before "10" and "Ä" beside "A".
    func sorted(byName name: (Element) -> String) -> [Element] {
        map { (name($0), $0) }
            .sorted { $0.0.localizedStandardCompare($1.0) == .orderedAscending }.map(\.1)
    }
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
            shown.insert(coordinators[thread.id]?.projectID(of: thread) ?? thread.projectID)
            for id in all where owners[id] == nil { owners[id] = thread }
        }
        let items = projects.filter { !$0.isPersonal && !shown.contains($0.id) }
            .map { ProjectListItem(project: $0, coordinator: owners[$0.id]) }
        guard order != .name else {
            return items.sorted(byName: \.project.name)
        }
        return items.map { ($0.project.usedAt, $0) }
            .sorted { ($0.0, $1.1.id) > ($1.0, $0.1.id) }.map(\.1)
    }
}
