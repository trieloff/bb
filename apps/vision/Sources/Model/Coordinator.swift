import Foundation

/// How a coordinator thread's project is doing, as the Decisions plugin for bb
/// (ai-ecoverse/bb-decisions) reports it for its own sidebar.
struct Coordinator: Identifiable, Hashable, Sendable {
    struct Metrics: Hashable, Sendable {
        let open: Int
        let draft: Int
        /// Of the open ones and the drafts.
        let failing: Int
        let issues: Int
        /// How many issues were closed on an average day of the last two weeks.
        var closedPerDay = 0.0
        /// How long the open issues take at that rate; nil if none was closed.
        var drainDays: Int?
    }

    /// Pull requests linked to threads archived lately.
    struct ArchivedPulls: Hashable, Sendable {
        let open: Int
        let draft: Int
        let merged: Int
        let closed: Int
    }

    /// What stands for one wherever there's no room for more.
    static let symbol = "point.3.filled.connected.trianglepath.dotted"

    /// The coordinator's thread.
    let id: String
    /// The projects it looks after; nil from a plugin that doesn't say.
    var projectIDs: [String]?
    let headline: String?
    let openQuestions: Int
    let openThreads: Int
    /// Nil for a project without a repository, or one not measured yet.
    var metrics: Metrics?
    var archivedPulls: ArchivedPulls?
    /// How many of its workers were archived lately, where that is what counts.
    var archivedWorkers: Int?
    /// How many threads were done with on an average day of the last two weeks,
    /// for a project without a repository.
    var threadsPerDay: Double?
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
