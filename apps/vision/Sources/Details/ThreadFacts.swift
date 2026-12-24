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
            case .inherit: "As set for all"
            case .all: "Everything"
            case .input: "Needs input only"
            case .muted: "Muted"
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
    /// Nil on a server without the plugin.
    private(set) var loudness: Loudness?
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
            loudness = nil
            failure = nil
        }
        self.session = session
        self.threadID = threadID
        async let machine = Self.machine(environmentIDs.first, session)
        async let changes = Self.changes(environmentIDs, session)
        async let loudness = Self.loudness(threadID, session)
        let facts = await (machine, changes, loudness)
        guard !Task.isCancelled, threadID == self.threadID else { return }
        self.machine = facts.0
        self.changes = facts.1
        self.loudness = facts.2
    }

    // MARK: - Reading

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

    private static func changes(_ environmentIDs: [String], _ session: ServerSession) async -> Changes? {
        guard !environmentIDs.isEmpty,
            let data = try? await ThreadBoard.send(
                rpc("bb--git", "status", ["keys": environmentIDs]), session)
        else { return nil }
        return try? changes(data)
    }

    /// Over all the thread's folders; nil if none of them has any to tell of.
    nonisolated static func changes(_ data: Data) throws -> Changes? {
        struct Row: Decodable {
            struct Workspace: Decodable {
                struct Totals: Decodable { let insertions, deletions, fileCount: Int }
                let allChanges: Totals
            }
            let workspace: Workspace?
        }
        let rows = try PluginAnswer.result([String: Row].self, data).values.compactMap(\.workspace)
        guard !rows.isEmpty else { return nil }
        return rows.reduce(into: Changes()) { sum, row in
            sum.files += row.allChanges.fileCount
            sum.insertions += row.allChanges.insertions
            sum.deletions += row.allChanges.deletions
        }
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
