import Foundation

/// A pull request with the thread it comes from.
struct FamilyPull: Identifiable, Equatable {
    let pull: PullRequest
    let environmentID: String
    let threadID: String
    var id: URL { pull.url }
}

extension ThreadBoard {
    /// The threads this one started, and those they started, the most urgent first.
    func descendants(of id: String) -> [ThreadSummary] {
        let children = Dictionary(grouping: threads) { $0.familyID }
        var found: [ThreadSummary] = []
        var seen: Set<String> = [id]
        var next = [id]
        while let current = next.popLast() {
            for child in children[current] ?? [] where seen.insert(child.id).inserted {
                found.append(child)
                next.append(child.id)
            }
        }
        return found.sorted { ($0.state, $1.updatedAt) < ($1.state, $0.updatedAt) }
    }

    /// Those of a thread and of all it started. What can be merged or needs
    /// something comes first, and what is done with last.
    func familyPulls(of thread: ThreadSummary) -> [FamilyPull] {
        var urls: Set<URL> = []
        return ([thread] + descendants(of: thread.id)).flatMap { member in
            member.environmentIDs.compactMap { id in
                pullRequests[id].map {
                    FamilyPull(pull: $0, environmentID: id, threadID: member.id)
                }
            }
        }
        .filter { urls.insert($0.id).inserted }
        .sorted { ($0.pull.rank, $1.pull.number) < ($1.pull.rank, $0.pull.number) }
    }
}

extension PullRequest {
    fileprivate var rank: Int {
        switch state {
        case .merged: 4
        case .closed: 5
        case .draft: 3
        case .open:
            switch isQueued && status?.tone == .ready ? .waiting : status?.tone {
            case .ready: 0
            case .problem: 1
            case .waiting, nil: 2
            }
        }
    }

    /// GitHub takes it now, as far as bb knows, and hasn't yet.
    var canMerge: Bool { state == .open && !isQueued && mergeability?.state == "mergeable" }

    /// How it stands, in words.
    var standing: String {
        switch state {
        case .merged: return "Merged"
        case .closed: return "Closed"
        case .draft: return checksWords.map { "Draft, \($0.lowercasedFirst)" } ?? "Draft"
        case .open: break
        }
        let words = openWords
        return isQueued && attention != "queued" ? "\(Self.queued), \(words.lowercasedFirst)" : words
    }

    private static let queued = "In the merge queue"

    private var openWords: String {
        switch attention {
        case "changes_requested": "Changes requested"
        case "conflicts": "Conflicts with its base"
        case "blocked": checks.state == "failing" ? checksWords ?? "Blocked" : "Blocked"
        case "review_requested": "Waits for a review"
        case "queued": Self.queued
        default: checksWords ?? (canMerge ? "Ready to merge" : "Open")
        }
    }

    private var checksWords: String? {
        switch checks.state {
        case "failing":
            checks.failedCount > 1 ? "\(checks.failedCount) checks fail" : "A check fails"
        case "pending":
            checks.pendingCount > 1 ? "\(checks.pendingCount) checks are running" : "A check is running"
        case "passing": "Checks are green"
        default: nil
        }
    }
}

extension String {
    fileprivate var lowercasedFirst: String { prefix(1).lowercased() + dropFirst() }
}
