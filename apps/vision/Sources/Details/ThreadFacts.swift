import Foundation
import Observation

/// What the server knows of a thread that neither its messages nor the list of
/// threads have: its machine, its changes, and when it may notify.
@MainActor
@Observable
final class ThreadFacts {
    struct Machine: Equatable, Sendable {
        let name: String
        let isConnected: Bool
        /// Where on it the thread works.
        let place: String?
    }

    struct Changes: Equatable, Sendable {
        var files = 0
        var insertions = 0
        var deletions = 0
    }

    enum Loudness: String, CaseIterable, Identifiable, Sendable, Codable {
        case inherit, all, input = "input-only", muted
        var id: Self { self }

        var title: String {
            switch self {
            case .inherit: "Default"
            case .all: "Everything"
            case .input: "Needs input only"
            case .muted: "Muted"
            }
        }
    }

    /// One that the base doesn't have yet.
    struct Commit: Identifiable, Equatable, Sendable, Decodable {
        let sha, shortSha, subject: String
        let authoredAt: Double
        var id: String { sha }
    }

    /// When the thread it belongs to hears of it.
    enum ParentNews: String, CaseIterable, Identifiable, Sendable, Codable {
        case auto, stuck, off
        var id: Self { self }

        var title: String {
            switch self {
            case .auto: "Auto"
            case .stuck: "When stuck"
            case .off: "Off"
            }
        }
    }

    enum MergeMethod: String, CaseIterable, Identifiable, Sendable, Encodable {
        case merge, squash, rebase
        var id: Self { self }

        /// In the page's words.
        var title: String {
            switch self {
            case .merge: "Merge"
            case .squash: "Squash merge"
            case .rebase: "Rebase and merge"
            }
        }
    }

    private(set) var machine: Machine?
    private(set) var changes: Changes?
    private(set) var commits: [Commit] = []
    /// The threads that began as a copy of it, by id.
    private(set) var forks: [String] = []
    /// Nil for a thread that belongs to none.
    private(set) var parentNews: ParentNews?
    /// Nil on a server without the plugin.
    private(set) var loudness: Loudness?
    /// All that bb connect shares; none on a server without the plugin.
    private(set) var servers: [SharedServer] = []
    private(set) var isCompacting = false
    /// Pull requests on their way, by environment.
    private(set) var merging: Set<String> = []
    /// Those bb took, which GitHub may still call open for a while.
    private(set) var merged: Set<String> = []
    var failure: String?

    @ObservationIgnored private var session: ServerSession?
    @ObservationIgnored private var threadID = ""

    func load(_ threadID: String, _ environmentIDs: [String], _ session: ServerSession) async {
        if threadID != self.threadID {
            machine = nil
            changes = nil
            commits = []
            forks = []
            parentNews = nil
            loudness = nil
            failure = nil
        }
        self.session = session
        self.threadID = threadID
        async let machine = Self.machine(environmentIDs.first, session)
        async let status = Self.status(environmentIDs, session)
        async let forks = Self.forks(threadID, session)
        async let parentNews = Self.parentNews(threadID, session)
        async let loudness = Self.loudness(threadID, session)
        let facts = await (machine, status, loudness, forks, parentNews)
        guard !Task.isCancelled, threadID == self.threadID else { return }
        self.machine = facts.0
        self.changes = facts.1.flatMap { try? Changes(Self.changes($0).values) }
        self.commits = facts.1.flatMap { try? Self.commits($0) } ?? []
        self.loudness = facts.2
        self.forks = facts.3
        self.parentNews = facts.4
    }

    // MARK: - Reading

    /// The method takes no input, and bb wants to see that it's null.
    func loadServers(_ session: ServerSession) async {
        guard
            let data = try? await ThreadBoard.send(
                Self.rpc("connect", "listShares", String?.none), session),
            let servers = try? SharedServer.listed(in: data), !Task.isCancelled
        else { return }
        self.servers = servers
    }

    private static func rpc(_ plugin: String, _ method: String, _ input: some Encodable)
        -> ThreadBoard.Request
    {
        .init(
            method: "POST", path: "plugins/\(plugin)/rpc/\(method)",
            body: try? JSONEncoder().encode(input))
    }

    private static func machine(_ environmentID: String?, _ session: ServerSession) async -> Machine? {
        struct Environment: Decodable {
            let hostId: String
            let branchName: String?
            let isWorktree: Bool?
        }
        struct Host: Decodable {
            let id, name, status: String
        }
        guard let environmentID,
            let data = try? await ThreadBoard.send(
                .init(method: "GET", path: "environments/\(environmentID)"), session),
            let environment = try? JSONDecoder().decode(Environment.self, from: data),
            let hosts = try? await ThreadBoard.send(.init(method: "GET", path: "hosts"), session),
            let host = try? JSONDecoder().decode([Host].self, from: hosts)
                .first(where: { $0.id == environment.hostId })
        else { return nil }
        let place = environment.branchName.map {
            environment.isWorktree == true ? "Worktree \($0)" : $0
        }
        return Machine(name: host.name, isConnected: host.status == "connected", place: place)
    }

    /// How the thread's folders stand, as the Git plugin tells it.
    private static func status(_ environmentIDs: [String], _ session: ServerSession) async -> Data? {
        guard !environmentIDs.isEmpty else { return nil }
        return try? await ThreadBoard.send(rpc("bb--git", "status", ["keys": environmentIDs]), session)
    }

    private static func forks(_ threadID: String, _ session: ServerSession) async -> [String] {
        struct Thread: Decodable { let id: String }
        let request = ThreadBoard.Request(
            method: "GET", path: "threads",
            query: [.init(name: "sourceThreadId", value: threadID), .init(name: "originKind", value: "fork")])
        guard let data = try? await ThreadBoard.send(request, session) else { return [] }
        return (try? JSONDecoder().decode([Thread].self, from: data).map(\.id)) ?? []
    }

    private static func parentNews(_ threadID: String, _ session: ServerSession) async -> ParentNews? {
        guard
            let data = try? await ThreadBoard.send(
                .init(method: "GET", path: "threads/\(threadID)"), session)
        else { return nil }
        return parentNews(data)
    }

    nonisolated static func parentNews(_ data: Data) -> ParentNews? {
        struct Thread: Decodable {
            let parentThreadId: String?
            let parentNotifications: ParentNews?
        }
        guard let thread = try? JSONDecoder().decode(Thread.self, from: data),
            thread.parentThreadId != nil
        else { return nil }
        return thread.parentNotifications
    }

    /// The changes in some folders, without those that have none to tell of.
    static func folders(_ environmentIDs: [String], _ session: ServerSession) async throws
        -> [String: Changes]
    {
        guard !environmentIDs.isEmpty else { return [:] }
        return try changes(
            await ThreadBoard.send(rpc("bb--git", "status", ["keys": environmentIDs]), session))
    }

    nonisolated static func changes(_ data: Data) throws -> [String: Changes] {
        struct Row: Decodable {
            struct Workspace: Decodable {
                struct Totals: Decodable { let insertions, deletions, fileCount: Int }
                let allChanges: Totals
            }
            let workspace: Workspace?
        }
        return try PluginAnswer.result([String: Row].self, data)
            .compactMapValues { row in
                (row.workspace?.allChanges).map {
                    Changes(
                        files: $0.fileCount, insertions: $0.insertions, deletions: $0.deletions)
                }
            }
    }

    /// The newest first.
    nonisolated static func commits(_ data: Data) throws -> [Commit] {
        struct Row: Decodable {
            struct Workspace: Decodable {
                struct Base: Decodable { let commits: [Commit]? }
                let mergeBase: Base?
            }
            let workspace: Workspace?
        }
        return try PluginAnswer.result([String: Row].self, data).values
            .flatMap { $0.workspace?.mergeBase?.commits ?? [] }
            .sorted { $0.authoredAt > $1.authoredAt }
    }

    private struct Own: Decodable { let own: Loudness }

    private static func loudness(_ threadID: String, _ session: ServerSession) async -> Loudness? {
        guard
            let data = try? await ThreadBoard.send(
                rpc("push-notifications", "threadNotifications.keyed", ["keys": [threadID]]), session),
            let rows = try? PluginAnswer.result([String: Own].self, data)
        else { return nil }
        // The plugin only names threads that differ from the rest.
        return rows[threadID]?.own ?? .inherit
    }

    // MARK: - Changing

    func set(_ loudness: Loudness) async {
        guard let session, let before = self.loudness, before != loudness else { return }
        self.loudness = loudness
        do {
            let input = ["threadId": threadID, "level": loudness.rawValue]
            _ = try await ThreadBoard.send(
                Self.rpc("push-notifications", "threadNotifications.set", input), session)
        } catch {
            self.loudness = before
            failure = error.localizedDescription
        }
    }

    func set(_ news: ParentNews) async {
        guard let session, let before = parentNews, before != news else { return }
        parentNews = news
        do {
            _ = try await ThreadBoard.send(
                .init(
                    method: "PATCH", path: "threads/\(threadID)",
                    body: try JSONEncoder().encode(["parentNotifications": news])), session)
        } catch {
            parentNews = before
            failure = error.localizedDescription
        }
    }

    func compact() async {
        guard let session, !isCompacting else { return }
        isCompacting = true
        defer { isCompacting = false }
        do {
            _ = try await ThreadBoard.send(
                .init(method: "POST", path: "threads/\(threadID)/compact"), session)
        } catch {
            failure = error.localizedDescription
        }
    }

    /// Answers whether GitHub took it.
    func merge(_ environmentID: String, by method: MergeMethod) async -> Bool {
        guard let session, merging.insert(environmentID).inserted else { return false }
        defer { merging.remove(environmentID) }
        let plugin = "bb--github-pr-status"
        do {
            _ = try await ThreadBoard.send(
                Self.rpc(
                    plugin, "merge", ["environmentId": environmentID, "method": method.rawValue]),
                session)
            merged.insert(environmentID)
            _ = try? await ThreadBoard.send(
                Self.rpc(plugin, "refresh", ["environmentId": environmentID]), session)
            return true
        } catch {
            failure = error.localizedDescription
            return false
        }
    }
}

extension ThreadFacts.Changes {
    /// Those of all a thread's folders; nil if there are none to tell of.
    init?(_ folders: some Collection<Self>) {
        guard !folders.isEmpty else { return nil }
        self.init(
            files: folders.reduce(0) { $0 + $1.files },
            insertions: folders.reduce(0) { $0 + $1.insertions },
            deletions: folders.reduce(0) { $0 + $1.deletions })
    }
}
