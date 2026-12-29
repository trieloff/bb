import Foundation

/// The pull request of a thread's branch, as bb's own GitHub plugin has it.
struct PullRequest: Identifiable, Hashable, Sendable, Decodable {
    enum State: String, Sendable, Decodable { case draft, open, merged, closed }

    struct Checks: Hashable, Sendable, Decodable {
        let state: String
        let failedCount: Int
        let pendingCount: Int
        /// Nil from a server that doesn't tell.
        var totalCount: Int?
        var passedCount: Int?
    }

    struct Mergeability: Hashable, Sendable, Decodable { let state: String }

    struct Status: Hashable, Sendable {
        enum Tone: Sendable { case waiting, ready, problem }
        let label: String
        let tone: Tone
    }

    let number: Int
    let title: String
    let url: URL
    let state: State
    let attention: String
    let checks: Checks
    /// Nil from a server that doesn't tell, and so is what follows.
    var mergeability: Mergeability?
    var inMergeQueue: Bool?

    var id: URL { url }

    /// To be merged once those before it are, whatever else there is to say of it. It's
    /// still open, and counts as that.
    var isQueued: Bool { state == .open && (inMergeQueue ?? (attention == "queued")) }

    var sign: GitHubSign { .init(state, isQueued: isQueued) }

    /// How its checks went, which stands beside its own sign.
    var checksSign: ChecksSign? { .init(checks.state, isDone: isDone) }

    /// How far they are, while they run.
    var checksProgress: ProgressSign? {
        guard checksSign == .running else { return nil }
        guard let total = checks.totalCount, let passed = checks.passedCount, checks.pendingCount > 0,
            total >= passed + checks.failedCount + checks.pendingCount
        else { return .running }
        return .results(
            passed: passed, failed: checks.failedCount, running: checks.pendingCount,
            skipped: total - passed - checks.failedCount - checks.pendingCount)
    }

    var checksWords: String? {
        checksSign.map { $0.words($0 == .failed ? checks.failedCount : checks.pendingCount) }
    }

    /// What stands between it and being merged, in the words of the web app.
    var status: Status? {
        switch state {
        case .merged: Status(label: "Merged", tone: .waiting)
        case .closed: Status(label: "Closed", tone: .waiting)
        case .draft, .open:
            remark ?? checksWords.map { Status(label: $0, tone: checksSign == .failed ? .problem : .waiting) }
        }
    }

    /// The same without its checks. Its sign says none of it.
    var remark: Status? {
        guard !isDone else { return nil }
        return switch attention {
        case "changes_requested": Status(label: "Changes requested", tone: .problem)
        case "conflicts": Status(label: "Conflicts", tone: .problem)
        case "blocked": Status(label: "Blocked", tone: .problem)
        case "review_requested": Status(label: "Needs review", tone: .waiting)
        case "queued": Status(label: "Queued", tone: .waiting)
        case "ready_to_merge": Status(label: "Ready", tone: .ready)
        default: nil
        }
    }

    /// By environment, reading each on its own so that one this version doesn't
    /// understand doesn't take the others along.
    static func byEnvironment(_ data: Data) throws -> [String: PullRequest] {
        struct Row: Decodable {
            let pullRequest: PullRequest?
            enum CodingKeys: CodingKey { case pullRequest }
            init(from decoder: any Decoder) throws {
                let values = try decoder.container(keyedBy: CodingKeys.self)
                pullRequest = try? values.decode(PullRequest.self, forKey: .pullRequest)
            }
        }
        return try PluginAnswer.result([String: Row].self, data).compactMapValues(\.pullRequest)
    }
}

extension GitHubSign {
    init(_ state: PullRequest.State, isQueued: Bool = false) {
        self =
            switch state {
            case .draft: .pullDraft
            case .open: isQueued ? .pullQueued : .pull
            case .merged: .pullMerged
            case .closed: .pullClosed
            }
    }
}
