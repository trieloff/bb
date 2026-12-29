import Foundation

/// How much is open, and who's at it: what the line at the bottom of a Mac's window says.
struct StatusCounts: Equatable {
    /// Nil where it isn't known, as without a project on GitHub.
    var issues: Int?
    /// Without drafts, as everywhere in the app.
    var pulls: Int?
    /// Those at work themselves, or with a worker that is. Nil without the Decisions plugin.
    var coordinators: Int?
    /// The threads at work that are no coordinators.
    var workers = 0

    init(attention: Attention?, decisions: Decisions?, threads: [ThreadSummary]) {
        let known = decisions.map { Set($0.coordinators.keys) }
        issues = attention?.issues
        pulls = attention?.pulls?.open
        coordinators = known.map { Attention.working(threads, among: $0).count }
        workers = threads.count { $0.state == .running && known?.contains($0.id) != true }
    }

    var counts: [CoordinatorFigures.Count] {
        func count(_ one: String, _ several: String, _ symbol: String, _ value: Int?)
            -> CoordinatorFigures.Count?
        {
            value.map { .init(label: $0 == 1 ? one : several, symbol: symbol, value: $0) }
        }
        return [
            count("open issue", "open issues", GitHubSign.issue.symbol, issues),
            count("open pull request", "open pull requests", GitHubSign.pull.symbol, pulls),
            count(
                "coordinator at work", "coordinators at work", AppTab.projects.symbol, coordinators),
            count("worker at work", "workers at work", AppTab.work.symbol, workers),
        ].compactMap(\.self)
    }
}
