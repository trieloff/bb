import Foundation

/// The pull request of a thread's branch, as bb's own GitHub plugin has it.
struct PullRequest: Identifiable, Hashable, Sendable, Decodable {
    enum State: String, Sendable, Decodable { case draft, open, merged, closed }

    struct Checks: Hashable, Sendable, Decodable {
        let state: String
        let failedCount: Int
        let pendingCount: Int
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

    /// What stands between it and being merged, in the words of the web app.
    var status: Status? {
        switch state {
        case .merged: return Status(label: "Merged", tone: .waiting)
        case .closed: return Status(label: "Closed", tone: .waiting)
        case .draft, .open: break
        }
        return switch attention {
        case "changes_requested": Status(label: "Changes requested", tone: .problem)
        case "conflicts": Status(label: "Conflicts", tone: .problem)
        case "blocked": Status(label: "Blocked", tone: .problem)
        case "review_requested": Status(label: "Needs review", tone: .waiting)
        case "queued": Status(label: "Queued", tone: .waiting)
        case "ready_to_merge": Status(label: "Ready", tone: .ready)
        default: checksStatus
        }
    }

    private var checksStatus: Status? {
        switch checks.state {
        case "failing": Status(label: "\(max(1, checks.failedCount)) failing", tone: .problem)
        case "pending": Status(label: "\(max(1, checks.pendingCount)) running", tone: .waiting)
        case "passing": Status(label: "Passing", tone: .waiting)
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
