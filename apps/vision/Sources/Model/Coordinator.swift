import Foundation

/// How a coordinator thread's project is doing, as the Decisions plugin for bb
/// (ai-ecoverse/bb-decisions) reports it for its own sidebar.
struct Coordinator: Identifiable, Hashable, Sendable {
    struct Metrics: Hashable, Sendable {
        let open: Int
        let draft: Int
        let failing: Int
        let issues: Int
    }

    /// Pull requests linked to threads archived lately.
    struct ArchivedPulls: Hashable, Sendable {
        let open: Int
        let draft: Int
        let merged: Int
        let closed: Int
    }

    /// The coordinator's thread.
    let id: String
    let headline: String?
    let openQuestions: Int
    let openThreads: Int
    /// Nil for a project without a repository, or one not measured yet.
    var metrics: Metrics?
    var archivedPulls: ArchivedPulls?
    /// How many of its workers were archived lately, where that is what counts.
    var archivedWorkers: Int?
    /// Each day's median hours to resolution, oldest first; nil without any.
    var resolutionHours: [Double?] = []

    /// Below this a project is quiet; the plugin's QUIET_COORDINATOR_MAX.
    private static let quietLoad = 5

    var load: Int {
        openThreads + (metrics.map { $0.issues + $0.open + $0.draft } ?? 0)
    }

    var isQuiet: Bool { openQuestions == 0 && load <= Self.quietLoad }

    /// Orders the hardest projects first, by backlog and by how slowly work is
    /// resolved. Rounded so that a small change doesn't reorder the list, and
    /// nil for a project nothing is known about.
    var difficulty: Double? {
        guard metrics != nil || openThreads > 0 || (archivedWorkers ?? 0) > 0 else { return nil }
        let recent = resolutionHours.suffix(7).compactMap { $0 }.sorted()
        let middle = recent.count / 2
        let median: Double =
            if recent.isEmpty {
                0
            } else if recent.count.isMultiple(of: 2) {
                (recent[middle - 1] + recent[middle]) / 2
            } else {
                recent[middle]
            }
        return ((log10(Double(1 + load)) + log10(1 + median)) * 10).rounded()
    }
}

/// What the plugin knows beyond bb's own list of threads.
struct Decisions: Equatable, Sendable {
    var coordinators: [String: Coordinator] = [:]
    /// When each snoozed thread wakes.
    var snoozes: [String: Date] = [:]
}

/// The plugin's answers, reading only the fields used here so a newer
/// version's extra ones don't matter.
enum DecisionsAnswer {
    static let plugin = "plugins/decisions/rpc"

    private struct Envelope<Result: Decodable>: Decodable { let result: Result }

    private struct Coordinators: Decodable {
        struct Row: Decodable {
            struct Metrics: Decodable {
                let prOpen, prDraft, prFailing, issuesOpen: Int
                let mttr: [Double?]?
            }
            struct Pulls: Decodable { let open, draft, merged, closed: Int }
            struct Stats: Decodable {
                let scope: String
                let resolved: Int
                let mttr: [Double?]?
            }
            let threadId: String
            let headline: String?
            let openThreads: Int?
            let openQuestions: Int?
            let metrics: Metrics?
            let archivedPulls: Pulls?
            let threadStats: Stats?
        }
        let coordinators: [Row]
    }

    private struct Lifecycle: Decodable {
        struct Row: Decodable {
            let threadId: String
            let snoozedUntil: Double
        }
        let rows: [Row]
    }

    static func coordinators(_ data: Data) throws -> [String: Coordinator] {
        let answer = try JSONDecoder().decode(Envelope<Coordinators>.self, from: data)
        let rows = answer.result.coordinators.map { row in
            Coordinator(
                id: row.threadId, headline: row.headline, openQuestions: row.openQuestions ?? 0,
                openThreads: row.openThreads ?? 0,
                metrics: row.metrics.map {
                    .init(
                        open: $0.prOpen, draft: $0.prDraft, failing: $0.prFailing,
                        issues: $0.issuesOpen)
                },
                archivedPulls: row.archivedPulls.map {
                    .init(open: $0.open, draft: $0.draft, merged: $0.merged, closed: $0.closed)
                },
                archivedWorkers: row.threadStats.flatMap { $0.scope == "workers" ? $0.resolved : nil },
                resolutionHours: row.metrics?.mttr ?? row.threadStats?.mttr ?? [])
        }
        return Dictionary(rows.map { ($0.id, $0) }) { first, _ in first }
    }

    static func snoozes(_ data: Data) throws -> [String: Date] {
        let answer = try JSONDecoder().decode(Envelope<Lifecycle>.self, from: data)
        return Dictionary(
            answer.result.rows.map {
                ($0.threadId, Date(timeIntervalSince1970: $0.snoozedUntil / 1000))
            }
        ) { first, _ in first }
    }
}
