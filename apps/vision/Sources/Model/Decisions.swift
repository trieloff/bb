import Foundation

/// What the Decisions plugin for bb (ai-ecoverse/bb-decisions) knows beyond
/// bb's own list of threads.
struct Decisions: Equatable, Sendable {
    struct Snooze: Hashable, Sendable {
        let until: Date
        let since: Date
    }

    /// How far a thread snoozed over and over has got on the plugin's ladder.
    struct Step: Hashable, Sendable {
        let index: Int
        let since: Date
    }

    var coordinators: [String: Coordinator] = [:]
    var snoozes: [String: Snooze] = [:]
    var steps: [String: Step] = [:]
    /// Empty with an older plugin.
    var projects: [String: ProjectState] = [:]
    /// Projects the person leaves alone on weekends.
    var weekdayProjects: Set<String> = []
    /// Threads put on the Automation shelf.
    var automation: Set<String> = []
    /// Settling a thread archives it. These are the ones from the last day.
    var settled: [ThreadSummary] = []
    var groupsByProject = true

    /// A thread that works, asks or got news since is back early.
    func isSnoozed(_ thread: ThreadSummary, at time: Date) -> Bool {
        guard let snooze = snoozes[thread.id], thread.state != .needsYou, thread.state != .running
        else { return false }
        return snooze.until > time && thread.attentionAt <= snooze.since
    }

    /// Whether it's a coordinator that said something nobody has read. One at work
    /// has more to say soon, one that asks is in the Inbox, and a snoozed one can wait.
    func hasNews(_ thread: ThreadSummary, at time: Date) -> Bool {
        coordinators[thread.id] != nil && [.unread, .failed].contains(thread.state)
            && !isSnoozed(thread, at: time)
    }
}

/// How long the plugin's quick snooze lasts: until tomorrow morning, and
/// longer each time a thread comes back with nothing new. The server decides
/// for itself; this says beforehand what it will decide.
struct QuickSnooze: Equatable, Sendable {
    let until: Date
    private let days: Int

    private static let ladder = [1, 2, 3, 5, 8, 13, 21, 30]
    private static let morning = 9

    init(
        _ thread: ThreadSummary, decisions: Decisions, at time: Date, calendar: Calendar = .current
    ) {
        var index = 0
        if let last = decisions.steps[thread.id], thread.attentionAt <= last.since {
            index = min(last.index + 1, Self.ladder.count - 1)
        }
        var days = Self.ladder[index]
        var until = Self.morning(in: days, from: time, calendar)
        if decisions.weekdayProjects.contains(thread.projectID) {
            // Saturday and Sunday, as the server has them, wherever this is.
            while [1, 7].contains(calendar.component(.weekday, from: until)) {
                days += 1
                until = Self.morning(in: days, from: time, calendar)
            }
        }
        self.until = until
        self.days = days
    }

    static func morning(in days: Int, from time: Date, _ calendar: Calendar = .current) -> Date {
        let day = calendar.date(byAdding: .day, value: days, to: time) ?? time
        return calendar.date(bySettingHour: morning, minute: 0, second: 0, of: day) ?? day
    }

    var title: String {
        switch days {
        case ...1: "Snooze until tomorrow"
        case ...6: "Snooze until \(until.formatted(.dateTime.weekday(.wide)))"
        default: "Snooze for \(days) days"
        }
    }
}

/// The Decisions plugin's answers, reading only the fields used here so a newer
/// version's extra ones don't matter.
enum DecisionsAnswer {
    static let plugin = "plugins/decisions/rpc"
    static let settings = "plugins/decisions/settings"

    private struct Coordinators: Decodable {
        struct Row: Decodable {
            struct Metrics: Decodable {
                let prOpen, prDraft, prFailing, issuesOpen: Int
                let drainDays: Int?
                let mttr: [Double?]?
            }
            struct Pulls: Decodable { let open, draft, merged, closed: Int }
            struct Stats: Decodable {
                let scope: String
                let resolved: Int
                let mttr: [Double?]?
            }
            let threadId: String
            let projectIds: [String]?
            let headline: String?
            let openThreads: Int?
            let openQuestions: Int?
            let metrics: Metrics?
            let archivedPulls: Pulls?
            let threadStats: Stats?
        }
        let coordinators: [Row]
    }

    static func coordinators(_ data: Data) throws -> [String: Coordinator] {
        let rows = try PluginAnswer.result(Coordinators.self, data).coordinators.map { row in
            Coordinator(
                id: row.threadId, projectIDs: row.projectIds,
                headline: row.headline.flatMap { Excerpt.lines(of: $0).nonEmpty },
                openQuestions: row.openQuestions ?? 0,
                openThreads: row.openThreads ?? 0,
                metrics: row.metrics.map {
                    .init(
                        open: $0.prOpen, draft: $0.prDraft, failing: $0.prFailing,
                        issues: $0.issuesOpen, drainDays: $0.drainDays)
                },
                archivedPulls: row.archivedPulls.map {
                    .init(open: $0.open, draft: $0.draft, merged: $0.merged, closed: $0.closed)
                },
                archivedWorkers: row.threadStats.flatMap { $0.scope == "workers" ? $0.resolved : nil },
                resolutionHours: row.metrics?.mttr ?? row.threadStats?.mttr ?? [])
        }
        return Dictionary(rows.map { ($0.id, $0) }) { first, _ in first }
    }

    static func projects(_ data: Data) throws -> [String: ProjectState] {
        struct Answer: Decodable {
            struct Row: Decodable {
                let projectId: String
                let archivedThreadUsedAt: Double?
                let isArchived: Bool?
            }
            let projects: [Row]
        }
        let rows = try PluginAnswer.result(Answer.self, data).projects.map {
            (
                $0.projectId,
                ProjectState(
                    usedAt: $0.archivedThreadUsedAt.map(Date.init(milliseconds:)),
                    isArchived: $0.isArchived ?? false)
            )
        }
        return Dictionary(rows) { first, _ in first }
    }

    private struct Lifecycle: Decodable {
        struct Row: Decodable {
            let threadId: String
            let snoozedUntil, snoozedAt: Double
        }
        struct Backoff: Decodable {
            let threadId: String
            let ladderStep: Int
            let snoozedAt: Double
        }
        let rows: [Row]
        let backoff: [Backoff]?
        let weekdayOnlyProjectIds: [String]?
    }

    /// Every snooze there is, which the plugin also answers a change of one with.
    static func snoozes(_ data: Data) throws -> [String: Decisions.Snooze] {
        let rows = try PluginAnswer.result(Lifecycle.self, data).rows.map {
            (
                $0.threadId,
                Decisions.Snooze(
                    until: Date(milliseconds: $0.snoozedUntil),
                    since: Date(milliseconds: $0.snoozedAt))
            )
        }
        return Dictionary(rows) { first, _ in first }
    }

    /// Adds the snoozes, and what the next ones depend on.
    static func readLifecycle(_ data: Data, into decisions: inout Decisions) throws {
        decisions.snoozes = try snoozes(data)
        let lifecycle = try PluginAnswer.result(Lifecycle.self, data)
        for row in lifecycle.backoff ?? [] {
            decisions.steps[row.threadId] = .init(
                index: row.ladderStep, since: Date(milliseconds: row.snoozedAt))
        }
        decisions.weekdayProjects = Set(lifecycle.weekdayOnlyProjectIds ?? [])
    }

    static func threadIDs(_ data: Data) throws -> [String] {
        struct Answer: Decodable { let threadIds: [String] }
        return try PluginAnswer.result(Answer.self, data).threadIds
    }

    static func groupsByProject(_ data: Data) throws -> Bool {
        struct Settings: Decodable {
            struct Values: Decodable { let groupThreadsByProject: Bool? }
            let values: Values
        }
        return try JSONDecoder().decode(Settings.self, from: data).values.groupThreadsByProject
            ?? true
    }

    /// When a quick snooze ends, as the server decided it.
    static func wakeTime(_ data: Data) -> Date? {
        struct Answer: Decodable { let snoozedUntil: Double }
        return (try? PluginAnswer.result(Answer.self, data)).map { Date(milliseconds: $0.snoozedUntil) }
    }
}
