import Foundation

/// What a search can find, in the order it's listed.
enum FindingKind: Int, CaseIterable, Identifiable, Sendable {
    case projects, threads, messages, work, files

    var id: Self { self }

    var title: String {
        switch self {
        case .projects: "Projects"
        case .threads: "Threads"
        case .messages: "Messages"
        case .work: "PRs and issues"
        case .files: "Files"
        }
    }
}

/// One of the things found.
enum Finding: Identifiable, Equatable, Sendable {
    /// With who looks after it, if someone does.
    case project(String, title: MarkedText, coordinatorID: String?)
    case thread(ThreadSummary, title: MarkedText)
    case message(ThreadSummary, MessageHit)
    case work(WorkHit, title: MarkedText)
    case file(FileHit)

    enum ID: Hashable, Sendable {
        case project(String)
        case thread(String)
        case message(String, Int?)
        case work(URL)
        case file(threadID: String, path: String)
    }

    var id: ID {
        switch self {
        case .project(let id, _, _): .project(id)
        case .thread(let thread, _): .thread(thread.id)
        case .message(let thread, let hit): .message(thread.id, hit.seq)
        case .work(let item, _): .work(item.url)
        case .file(let hit): .file(threadID: hit.place.threadID, path: hit.path)
        }
    }
}

struct MessageHit: Equatable, Sendable {
    enum Author: Equatable, Sendable { case person, agent, system }

    let author: Author
    let text: MarkedText
    /// The message's number in its thread.
    let seq: Int?
}

/// A pull request or an issue.
struct WorkHit: Decodable, Equatable, Sendable {
    enum Kind: String, Decodable, Sendable { case pull, issue }
    enum State: String, Decodable, Sendable { case open, draft, merged, closed }
    enum Checks: String, Decodable, Sendable { case passing, failing, pending }

    let kind: Kind
    let repo: String
    let number: Int
    let title: String
    let state: State
    let checks: Checks?
    let url: URL
    let updatedAt: Double?
    /// The thread that works on it.
    let threadId: String?
    /// Nil from an older bb-decisions.
    var inMergeQueue: Bool?
    /// Why an issue was closed, if the plugin tells.
    var reason: String?

    var sign: GitHubSign {
        switch (kind, state) {
        case (.pull, .open): inMergeQueue == true ? .pullQueued : .pull
        case (.pull, .draft): .pullDraft
        case (.pull, .merged): .pullMerged
        case (.pull, .closed): .pullClosed
        case (.issue, .closed): reason == "not_planned" ? .issueUnplanned : .issueCompleted
        case (.issue, _): .issue
        }
    }

    var checksSign: ChecksSign? { .init(checks?.rawValue, isDone: sign.isDone) }

    var date: Date? { updatedAt.map(Date.init(milliseconds:)) }
}

/// Where files are looked for: the workspace of a project's latest thread, which
/// then shows the one chosen.
struct FilePlace: Equatable, Sendable {
    let projectID: String
    let projectName: String
    let threadID: String
    let environmentID: String?

    /// No more projects than this are asked at once.
    static let limit = 5

    /// Those of the last threads, one for each project.
    static func latest(among threads: [ThreadSummary]) -> [FilePlace] {
        var projects: Set<String> = []
        return Array(
            threads.sorted { ($0.attentionAt, $0.id) > ($1.attentionAt, $1.id) }
                .filter { !$0.environmentIDs.isEmpty && projects.insert($0.projectID).inserted }
                .prefix(limit)
                .map {
                    FilePlace(
                        projectID: $0.projectID, projectName: $0.projectName, threadID: $0.id,
                        environmentID: $0.environmentIDs.first)
                })
    }
}

struct FileHit: Equatable, Sendable {
    let place: FilePlace
    let path: String
    let name: MarkedText
    /// Nil for a file at the top.
    let folder: MarkedText?
    let score: Double

    init(place: FilePlace, path: String, positions: [Int], score: Double) {
        self.place = place
        self.path = path
        self.score = score
        let slash = path.lastIndex(of: "/")
        let start = slash.map { path.index(after: $0) } ?? path.startIndex
        let lead = path.utf16.distance(from: path.startIndex, to: start)
        name = MarkedText(
            String(path[start...]), positions: positions.filter { $0 >= lead }.map { $0 - lead })
        folder = slash.map {
            MarkedText(String(path[..<$0]), positions: positions.filter { $0 < lead - 1 })
        }
    }
}

/// A section's things, and how many there are.
struct Found: Equatable, Sendable {
    var items: [Finding] = []
    /// Whether there are more than those.
    var isCapped = false
    /// Why some may be missing.
    var remark: String?
    /// What was looked through, if not all.
    var places: [String] = []

    var count: String { "\(items.count.formatted())\(isCapped ? "+" : "")" }
}

// MARK: - What the server answers

/// bb's own search of threads and their messages.
struct ThreadHits: Decodable, Sendable {
    struct Group: Decodable, Sendable {
        let total: Int
        let results: [Row]
    }

    struct Row: Decodable, Sendable {
        let thread: SidebarBootstrap.Thread
        let matches: [Match]
    }

    struct Match: Decodable, Sendable {
        struct Span: Decodable, Sendable { let start, end: Int }
        let sourceKind: String
        let text: String
        let highlightRanges: [Span]
        let sourceSeq: Int?

        var marked: MarkedText {
            MarkedText(text, ranges: highlightRanges.filter { $0.start < $0.end }.map { $0.start..<$0.end })
        }

        /// Whether the thread was started with it: it's what the thread is about, while long
        /// ones mention nearly everything at some time.
        var isBeginning: Bool { author == .person && sourceSeq == 1 }

        var author: MessageHit.Author? {
            switch sourceKind {
            case "user_message": .person
            case "assistant_message": .agent
            case "system_message": .system
            default: nil
            }
        }
    }

    let active, archived: Group

    /// Whether the server has more than it sent.
    var isCapped: Bool {
        active.total > active.results.count || archived.total > archived.results.count
    }

    func found(
        words: [String], names: [String: String], at time: Date,
        leaving sieve: ([ThreadSummary]) -> (ThreadSummary) -> Bool
    ) -> (threads: Found, messages: Found) {
        // Only the first few are on show at once, so the archived ones can't all come last.
        let rows = (active.results + archived.results).map {
            ($0.thread.summary(projectName: names[$0.thread.projectId] ?? "", at: time), $0.matches)
        }.sorted { $0.0.attentionAt > $1.0.attentionAt }
        let isLeft = sieve(rows.map(\.0))
        var threads = Found(isCapped: isCapped)
        var messages = Found(isCapped: isCapped)
        // Titles with only some of the words, and messages in the middle of a thread.
        var others: (threads: [Finding], messages: [Finding]) = ([], [])
        for (thread, matches) in rows where isLeft(thread) {
            var isNamed = false
            for match in matches {
                if let author = match.author {
                    let hit = MessageHit(author: author, text: match.marked, seq: match.sourceSeq)
                    if match.isBeginning {
                        messages.items.append(.message(thread, hit))
                    } else {
                        others.messages.append(.message(thread, hit))
                    }
                } else if !isNamed {
                    isNamed = true
                    // The server cuts long ones short.
                    let title = match.text == thread.title
                        ? match.marked
                        : MarkedText(thread.title, words: words)
                    if words.allSatisfy({ thread.title.localizedStandardContains($0) }) {
                        threads.items.append(.thread(thread, title: title))
                    } else {
                        others.threads.append(.thread(thread, title: title))
                    }
                }
            }
        }
        threads.items += others.threads
        messages.items += others.messages
        return (threads, messages)
    }
}

struct WorkAnswer: Decodable, Sendable {
    let results: [WorkHit]
    let capped: Bool
    let failure: String?
}

struct PathsAnswer: Decodable, Sendable {
    struct Path: Decodable, Sendable {
        let kind: String
        let path: String
        let score: Double
        let positions: [Int]
    }
    let paths: [Path]
    let truncated: Bool
}
