import Foundation

/// What the Decisions plugin knows about a project beyond bb's open threads.
struct ProjectState: Hashable, Sendable {
    /// When something was last done in one of its archived threads.
    var usedAt: Date?
    /// Whether its repository is archived on GitHub.
    var isArchived = false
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

/// The projects no coordinator looks after.
struct OtherProjects: Equatable, Sendable {
    private(set) var current: [ProjectSummary] = []
    /// Those whose repository is archived.
    private(set) var archived: [ProjectSummary] = []

    var isEmpty: Bool { current.isEmpty && archived.isEmpty }

    init(_ projects: [ProjectSummary], decisions: Decisions, by order: CoordinatorOrder) {
        var covered: Set<String> = []
        for thread in projects.flatMap(\.threads) {
            guard let coordinator = decisions.coordinators[thread.id] else { continue }
            // One can have its thread in a project it doesn't look after.
            covered.formUnion(coordinator.projectIDs ?? [thread.projectID])
        }
        let others = projects.filter { !$0.isPersonal && !covered.contains($0.id) }
        let sorted =
            if order == .name {
                others.sorted(byName: \.name)
            } else {
                others.map { ($0.usedAt(with: decisions.projects[$0.id]), $0) }
                    .sorted { ($0.0, $1.1.id) > ($1.0, $0.1.id) }.map(\.1)
            }
        for project in sorted {
            if decisions.projects[project.id]?.isArchived == true {
                archived.append(project)
            } else {
                current.append(project)
            }
        }
    }
}

extension ProjectSummary {
    /// When something was last done in it, also in threads that are archived by now.
    fileprivate func usedAt(with state: ProjectState?) -> Date {
        max(usedAt, state?.usedAt ?? .distantPast)
    }
}
