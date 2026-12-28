import SwiftUI

/// What the plugin tells of pages whose source it knows. All of it may be missing, as
/// older ones don't know it.
extension LinkPreviews {
    /// Something on GitHub.
    struct GitHub: Decodable, Equatable, Sendable {
        struct Label: Decodable, Equatable, Hashable, Sendable {
            let name: String
            /// As GitHub writes it, without the #.
            let color: String
        }

        /// How it stands, or how it went.
        enum State: String, Sendable {
            case open, draft, merged, closed, completed
            case notPlanned = "not-planned"
            case success, failure, running, queued, cancelled, skipped
        }

        let type, repo: String
        let number: Int?
        let state, checks: String?
        let additions, deletions, comments, stars, seconds: Int?
        let labels: [Label]?
        let ref, workflow: String?
        /// Nil from an older plugin.
        var inMergeQueue: Bool?

        var standing: State? { state.flatMap(State.init) }
        /// For a pull request or an issue, if it's known how it stands.
        var sign: GitHubSign? {
            switch (type, standing) {
            case ("pull", .open): inMergeQueue == true ? .pullQueued : .pull
            case ("pull", .draft): .pullDraft
            case ("pull", .merged): .pullMerged
            case ("pull", .closed): .pullClosed
            case ("issue", .open): .issue
            case ("issue", .completed), ("issue", .closed): .issueCompleted
            case ("issue", .notPlanned): .issueUnplanned
            default: nil
            }
        }
        var word: String? { sign?.word ?? standing?.word }
        var shade: Shade? { sign?.shade ?? standing?.shade }
        var name: String { repo.split(separator: "/").last.map(String.init) ?? repo }

        /// Where on GitHub it is.
        var place: String {
            if let number { return "\(name) #\(number)" }
            return type == "repository" ? "GitHub" : [name, workflow, ref].compactMap(\.self).joined(separator: " · ")
        }
    }

    /// What someone wrote on X.
    struct Post: Decodable, Equatable, Sendable {
        struct Quote: Decodable, Equatable, Sendable {
            let name: String
            let handle: String?
            let text: String
        }

        let name: String
        let handle: String?
        let text: String
        /// A photo or a video that the plugin only knows of.
        let media: String?
        let quote: Quote?
    }

    /// A few lines of a file, or how something is declared.
    struct Code: Decodable, Equatable, Sendable {
        let path: String?
        /// The number of the first one.
        let from: Int?
        let lines: [String]
    }
}

extension LinkPreviews.GitHub.State {
    var word: String {
        switch self {
        case .open: "Open"
        case .draft: "Draft"
        case .merged: "Merged"
        case .closed, .completed: "Closed"
        case .notPlanned: "Not planned"
        case .success: "Passed"
        case .failure: "Failed"
        case .running: "Running"
        case .queued: "Waiting"
        case .cancelled: "Cancelled"
        case .skipped: "Skipped"
        }
    }
}

extension LinkPreviews.GitHub {
    var checksWord: String? {
        switch checks {
        case "success": "Checks passed"
        case "failure": "Checks failed"
        case "pending": "Checks running"
        default: nil
        }
    }

    var time: String? {
        seconds.map {
            Duration.seconds($0).formatted(
                .units(allowed: [.hours, .minutes, .seconds], width: .narrow, maximumUnitCount: 2))
        }
    }

    private var kind: String {
        switch type {
        case "pull": "Pull request"
        case "issue": "Issue"
        case "comment": "Comment on"
        case "commit": "Commit"
        case "release": "Release"
        case "run": "Run"
        case "job": "Job"
        case "file": "File"
        default: "Repository"
        }
    }

    /// All of it as one sentence.
    func sentence(_ title: String, by author: String?) -> String {
        let place = type == "repository" ? "" : [number.map { " \($0)" }, " in \(name)"].compactMap(\.self).joined()
        let lines = additions.flatMap { added in deletions.map { "\(added) lines added, \($0) removed" } }
        let words = comments.flatMap { $0 == 0 ? nil : $0 == 1 ? "1 comment" : "\($0) comments" }
        let facts = [
            sign?.spoken ?? standing?.word.lowercased(), checksWord?.lowercased(), lines, words, stars.map { "\($0) stars" },
            author.map { "by \($0)" },
        ]
        return "\(kind)\(place): " + ([title] + facts.compactMap(\.self)).joined(separator: ", ")
    }
}

extension LinkPreviews.Post {
    var mediaWord: String? {
        switch media {
        case "photo": "Photo"
        case "video": "Video"
        default: nil
        }
    }

    var sentence: String {
        let quoted = quote.map { ", quoting \($0.name): \($0.text)" } ?? ""
        return "\(name) on X: \(text)\(quoted)" + (mediaWord.map { ", with a \($0.lowercased())" } ?? "")
    }
}
