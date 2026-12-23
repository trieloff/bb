import Foundation

/// The sections of the list. Without the Decisions plugin: what's live, what's
/// pinned, and the rest by project. With it, coordinators and snoozed threads
/// get the places they have in the plugin's own sidebar.
struct ThreadShelves: Equatable, Sendable {
    var now: [ThreadSummary] = []
    var pinned: [ThreadSummary] = []
    var coordinators: [ThreadSummary] = []
    /// Coordinators with little going on, or waiting for something.
    var moreCoordinators: [ThreadSummary] = []
    var projects: [ProjectSummary] = []
    var snoozed: [ThreadSummary] = []

    init(projects all: [ProjectSummary], decisions: Decisions, at time: Date) {
        var live: [ThreadSummary] = []
        for project in all {
            var rest: [ThreadSummary] = []
            for thread in project.threads {
                let coordinator = decisions.coordinators[thread.id]
                let isSnoozed = decisions.snoozes[thread.id].map { $0 > time } ?? false
                if thread.state == .needsYou {
                    live.append(thread)
                } else if let coordinator, !thread.isPinned {
                    // An unread report is the normal state of a coordinator,
                    // so neither it nor a turn moves one.
                    let isAsking = coordinator.openQuestions > 0
                    if coordinator.isQuiet || (isSnoozed && !isAsking) {
                        moreCoordinators.append(thread)
                    } else {
                        coordinators.append(thread)
                    }
                } else if coordinator != nil {
                    pinned.append(thread)
                } else if isSnoozed, thread.state == .idle || thread.state == .unread {
                    snoozed.append(thread)
                } else if thread.isLive {
                    live.append(thread)
                } else if thread.isPinned {
                    pinned.append(thread)
                } else {
                    rest.append(thread)
                }
            }
            if !rest.isEmpty {
                projects.append(ProjectSummary(id: project.id, name: project.name, threads: rest))
            }
        }
        now = live.sorted { ($0.state, $1.updatedAt) < ($1.state, $0.updatedAt) }
        coordinators = Self.hardestFirst(coordinators, decisions)
        moreCoordinators = Self.hardestFirst(moreCoordinators, decisions)
        snoozed.sort {
            (decisions.snoozes[$0.id] ?? .distantFuture) < (decisions.snoozes[$1.id] ?? .distantFuture)
        }
    }

    var isEmpty: Bool {
        now.isEmpty && pinned.isEmpty && coordinators.isEmpty && moreCoordinators.isEmpty
            && projects.isEmpty && snoozed.isEmpty
    }

    private static func hardestFirst(
        _ threads: [ThreadSummary], _ decisions: Decisions
    ) -> [ThreadSummary] {
        let ranked = threads.map { ($0, decisions.coordinators[$0.id]?.difficulty ?? -1) }
        return ranked.sorted {
            ($1.1, $1.0.updatedAt, $0.0.id) < ($0.1, $0.0.updatedAt, $1.0.id)
        }.map(\.0)
    }
}
