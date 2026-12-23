import Foundation

/// A place in the list. Without the Decisions plugin those are `now`, `pinned`
/// and the projects; with it, the ones of the plugin's own sidebar.
enum ThreadShelf: String, Hashable, Sendable {
    case now, project
    case pinned, coordinators, moreCoordinators, nextAction, waiting, slopCop, automation, snoozed
    case settled

    /// In the order they're listed.
    static let ofDecisions: [ThreadShelf] = [
        .pinned, .coordinators, .moreCoordinators, .nextAction, .waiting, .slopCop, .automation,
        .snoozed, .settled,
    ]

    var title: String {
        switch self {
        case .now: "Now"
        case .project: "Project"
        case .pinned: "Pinned"
        case .coordinators: "Coordinators"
        case .moreCoordinators: "More Coordinators"
        case .nextAction: "Next Action"
        case .waiting: "Waiting"
        case .slopCop: "SlopCop"
        case .automation: "Automation"
        case .snoozed: "Snoozed"
        case .settled: "Settled"
        }
    }

    var isOfCoordinators: Bool { self == .coordinators || self == .moreCoordinators }

    /// Whether it can be folded, and is until the person opens it.
    enum Folding { case never, open, folded }

    var folding: Folding {
        switch self {
        case .now, .project, .pinned, .nextAction: .never
        case .coordinators, .waiting: .open
        case .moreCoordinators, .slopCop, .automation, .snoozed, .settled: .folded
        }
    }

    /// Where the person put it away, if they did.
    enum Parking { case snoozed, settled }

    var parking: Parking? {
        switch self {
        case .snoozed: .snoozed
        case .settled: .settled
        default: nil
        }
    }
}

/// When each thread came to the shelf it's on. A thread keeps its place for as
/// long as it stays there, whatever else happens to it.
struct ShelfArrivals: Equatable, Sendable {
    private struct Arrival: Equatable, Sendable {
        let shelf: ThreadShelf
        let date: Date
    }

    private var arrivals: [String: Arrival] = [:]

    mutating func follow(_ threads: [ThreadSummary], _ decisions: Decisions, at time: Date) {
        for thread in threads {
            let shelf = ThreadShelves.shelf(of: thread, decisions, at: time)
            let last = arrivals[thread.id]
            guard last?.shelf != shelf else { continue }
            arrivals[thread.id] = Arrival(
                shelf: shelf, date: last == nil ? Self.date(of: thread, on: shelf) : time)
        }
    }

    func date(of thread: ThreadSummary, on shelf: ThreadShelf) -> Date {
        if let arrival = arrivals[thread.id], arrival.shelf == shelf { return arrival.date }
        return Self.date(of: thread, on: shelf)
    }

    /// As far as the server's own dates tell.
    private static func date(of thread: ThreadSummary, on shelf: ThreadShelf) -> Date {
        shelf == .waiting ? thread.updatedAt : thread.attentionAt
    }
}

/// The sections of the list.
struct ThreadShelves: Equatable, Sendable {
    struct Section: Identifiable, Equatable, Sendable {
        let shelf: ThreadShelf
        let id: String
        let title: String
        let groups: [Group]

        var isByProject: Bool { groups.contains { $0.name != nil } }
    }

    /// The families of one project, or all of a section's.
    struct Group: Identifiable, Equatable, Sendable {
        let id: String
        /// Nil for families that aren't listed by project.
        var name: String?
        var families: [ThreadFamily]
    }

    private(set) var sections: [Section] = []

    /// Without the plugin: what's live, what's pinned, and the rest by project.
    init(projects: [ProjectSummary]) {
        var now: [ThreadSummary] = []
        var pinned: [ThreadSummary] = []
        var rest: [(ProjectSummary, [ThreadSummary])] = []
        for project in projects {
            let threads = project.threads
                .filter { $0.familyID == nil || $0.isLive }
                .sorted { $0.updatedAt > $1.updatedAt }
            now += threads.filter(\.isLive)
            pinned += threads.filter { !$0.isLive && $0.isPinned }
            let others = threads.filter { !$0.isLive && !$0.isPinned }
            if !others.isEmpty { rest.append((project, others)) }
        }
        now.sort { ($0.state, $1.updatedAt) < ($1.state, $0.updatedAt) }
        add(.now, now.map { ThreadFamily($0) })
        add(.pinned, pinned.map { ThreadFamily($0) })
        for (project, threads) in rest {
            sections.append(
                Section(
                    shelf: .project, id: project.id, title: project.name,
                    groups: [Group(id: project.id, families: threads.map { ThreadFamily($0) })]))
        }
    }

    init(
        projects: [ProjectSummary], settled: [ThreadSummary], decisions: Decisions,
        arrivals: ShelfArrivals = ShelfArrivals(), at time: Date
    ) {
        let threads = projects.flatMap(\.threads)
        // One brought back a moment ago may be in both lists.
        let current = Set(threads.map(\.id))
        let families = ThreadFamily.families(
            of: threads + settled.filter { !current.contains($0.id) },
            coordinators: Set(decisions.coordinators.keys),
            on: { Self.shelf(of: $0, decisions, at: time) },
            since: {
                if let archivedAt = $0.archivedAt { return archivedAt }
                let shelf = Self.shelf(of: $0, decisions, at: time)
                if shelf == .snoozed, let snooze = decisions.snoozes[$0.id] { return snooze.since }
                return arrivals.date(of: $0, on: shelf)
            }
        ).map { family in
            var family = family
            family.shelf = Self.rootShelf(of: family, decisions, at: time)
            return family
        }
        let shelves = Dictionary(grouping: families, by: \.shelf)
        // A coordinator stands for its project, so those have no groups.
        let grouped = families.filter { !$0.shelf.isOfCoordinators }
        let isGrouping =
            decisions.groupsByProject && Set(grouped.map(\.thread.projectID)).count > 1
        for shelf in ThreadShelf.ofDecisions {
            let sorted = (shelves[shelf] ?? []).sorted(by: Self.order(on: shelf, decisions))
            add(shelf, sorted, by: isGrouping && !shelf.isOfCoordinators ? projects : nil)
        }
    }

    var isEmpty: Bool { sections.isEmpty }

    private mutating func add(
        _ shelf: ThreadShelf, _ families: [ThreadFamily], by projects: [ProjectSummary]? = nil
    ) {
        guard !families.isEmpty else { return }
        var groups = [Group(id: shelf.rawValue, families: families)]
        if let projects {
            // The personal project comes last, as in the plugin's sidebar, and
            // before it any the server no longer lists.
            let places = projects.enumerated().map {
                ($1.id, $1.isPersonal ? projects.count + 1 : $0)
            }
            let order = Dictionary(places) { first, _ in first }
            groups = Dictionary(grouping: families, by: \.thread.projectID)
                .sorted { a, b in
                    (order[a.key] ?? projects.count, a.key) < (order[b.key] ?? projects.count, b.key)
                }
                .map { id, families in
                    Group(
                        id: "\(shelf.rawValue) \(id)", name: families[0].thread.projectName,
                        families: families)
                }
        }
        sections.append(
            Section(shelf: shelf, id: shelf.rawValue, title: shelf.title, groups: groups))
    }

    // MARK: - The plugin's rules

    /// Where a thread belongs by itself.
    static func shelf(
        of thread: ThreadSummary, _ decisions: Decisions, at time: Date
    ) -> ThreadShelf {
        if thread.archivedAt != nil { return .settled }
        if decisions.coordinators[thread.id] != nil {
            // An unread report is the normal state of a coordinator, so neither
            // it nor a turn moves one.
            if !thread.isPinned { return .coordinators }
        } else if decisions.isSnoozed(thread, at: time) {
            return .snoozed
        }
        // A question is up to the person alone, so it's on top until answered.
        if thread.isPinned || thread.state == .needsYou { return .pinned }
        return thread.state == .running ? .waiting : .nextAction
    }

    /// Where a family goes for what its first thread is.
    private static func rootShelf(
        of family: ThreadFamily, _ decisions: Decisions, at time: Date
    ) -> ThreadShelf {
        if family.shelf == .coordinators, let coordinator = decisions.coordinators[family.id] {
            let isSnoozed =
                coordinator.openQuestions == 0 && decisions.isSnoozed(family.thread, at: time)
            return coordinator.isQuiet || isSnoozed ? .moreCoordinators : .coordinators
        }
        let automatic: ThreadShelf? =
            if decisions.automation.contains(family.id) {
                .automation
            } else if family.thread.originPlugin == "slopcop" {
                .slopCop
            } else {
                nil
            }
        guard let automatic else { return family.shelf }
        // Folded shelves, where a question must not hide.
        let isAsking = family.shelf == .nextAction && family.state == .needsYou
        let isActive = family.shelf == .nextAction || family.shelf == .waiting
        return isActive && !isAsking ? automatic : family.shelf
    }

    /// The families that came to a shelf last lead it, except where something
    /// else counts: the plugin's difficulty of a project, or the pinned order.
    private static func order(
        on shelf: ThreadShelf, _ decisions: Decisions
    ) -> (ThreadFamily, ThreadFamily) -> Bool {
        func rank(_ family: ThreadFamily) -> (Double, String) {
            switch shelf {
            case .coordinators, .moreCoordinators:
                (-(decisions.coordinators[family.id]?.difficulty ?? -1), family.pinOrder ?? "~")
            case .pinned: (family.state == .needsYou ? 0 : 1, family.pinOrder ?? "~")
            default: (0, "")
            }
        }
        return { a, b in
            let (first, second) = (rank(a), rank(b))
            if first != second { return first < second }
            return (b.arrivedAt, b.thread.createdAt, a.id) < (a.arrivedAt, a.thread.createdAt, b.id)
        }
    }
}
