import Foundation
import Observation

/// The threads put away for good, the latest first, read as far as the person
/// scrolls.
@MainActor
@Observable
final class ThreadArchive {
    private(set) var threads: [ThreadSummary] = []
    private(set) var hasMore = true
    private(set) var failure: String?
    /// Changes with every page, for the end of the list to ask for another.
    private(set) var pages = 0

    @ObservationIgnored private var offset = 0
    /// Which of them to read; all of them by default.
    struct Filter: Equatable, Sendable {
        var projectID: String?
        /// The thread that started them.
        var parentID: String?
        /// Only these, which then all come at once.
        var threadIDs: Set<String>?
    }

    private var filter = Filter()
    @ObservationIgnored private var isLoading = false
    /// An answer from before the last start doesn't count.
    @ObservationIgnored private var round = 0

    static let pageSize = 100
    /// The server takes no more ids than this at once.
    static let mostIDs = 200

    typealias Send = Searcher.Send

    /// Everything older than this may still be missing.
    var horizon: Date? { hasMore ? threads.last?.archivedAt : nil }

    /// The same for a list that may have been narrowed down just now. Threads that are asked
    /// for by their ids come in no order, so until they're there everything waits: nothing
    /// is put between rows already on show.
    func horizon(for filter: Filter) -> Date? {
        guard filter.threadIDs != nil else { return horizon }
        let isNew = filter.threadIDs != self.filter.threadIDs
        return isNew || hasMore && failure == nil ? .distantFuture : nil
    }

    func hasMore(for filter: Filter) -> Bool { hasMore || filter.threadIDs != self.filter.threadIDs }

    /// Reads the latest. What's there stays until the answer.
    /// - Parameter keepsPages: whether the older ones stay after that, too, for a list that's
    ///   scrolled down to them.
    func restart(
        _ filter: Filter = Filter(), keepsPages: Bool = false, names: [String: String],
        send: @escaping Send
    ) async {
        round += 1
        isLoading = false
        if filter != self.filter {
            threads = []
            hasMore = true
            failure = nil
            pages = 0
        }
        self.filter = filter
        await load(from: 0, keepsPages: keepsPages, names: names, send: send)
    }

    func more(names: [String: String], send: @escaping Send) async {
        guard hasMore else { return }
        await load(from: offset, names: names, send: send)
    }

    func forget(_ id: String) { threads.removeAll { $0.id == id } }

    private func load(
        from start: Int, keepsPages: Bool = false, names: [String: String], send: @escaping Send
    ) async {
        guard !isLoading else { return }
        isLoading = true
        let round = round
        defer { if round == self.round { isLoading = false } }
        do {
            var query = [URLQueryItem(name: "archived", value: "true")]
            if filter.threadIDs == nil {
                query.append(URLQueryItem(name: "limit", value: String(Self.pageSize)))
                query.append(URLQueryItem(name: "offset", value: String(start)))
            }
            if let id = filter.projectID { query.append(URLQueryItem(name: "projectId", value: id)) }
            if let id = filter.parentID {
                query.append(URLQueryItem(name: "parentThreadId", value: id))
            }
            let page = try await Self.page(query, of: filter.threadIDs, send)
            guard round == self.round, !Task.isCancelled else { return }
            let next = page.map {
                $0.summary(projectName: names[$0.projectId] ?? "Another project", at: .now)
            }
            let isWhole = filter.threadIDs != nil || page.count < Self.pageSize
            let older = keepsPages && !isWhole ? older(than: next) : []
            if older.isEmpty {
                let before = start == 0 ? [] : threads
                let known = Set(before.map(\.id))
                threads = before + next.filter { !known.contains($0.id) }
                offset = start + page.count
                hasMore = !isWhole
            } else {
                threads = next + older
                offset = threads.count
            }
            failure = nil
            pages += 1
        } catch {
            guard round == self.round, !Task.isCancelled, !(error is CancellationError) else { return }
            failure = Searcher.words(for: error)
        }
    }

    /// What's there already and goes on after the first page. Nothing if there may be others
    /// between the two.
    private func older(than page: [ThreadSummary]) -> [ThreadSummary] {
        let known = Set(page.map(\.id))
        guard let last = threads.lastIndex(where: { known.contains($0.id) }) else { return [] }
        return threads[(last + 1)...].filter { !known.contains($0.id) }
    }

    /// One page, or all with these ids.
    private static func page(
        _ query: [URLQueryItem], of ids: Set<String>?, _ send: Send
    ) async throws -> [SidebarBootstrap.Thread] {
        func read(_ query: [URLQueryItem]) async throws -> [SidebarBootstrap.Thread] {
            let data = try await send(
                ThreadBoard.Request(method: "GET", path: "threads", query: query))
            return try await Task.detached {
                try JSONDecoder().decode([SidebarBootstrap.Thread].self, from: data)
            }.value
        }
        guard let ids else { return try await read(query) }
        let sorted = ids.sorted()
        var threads: [SidebarBootstrap.Thread] = []
        for start in stride(from: 0, to: sorted.count, by: mostIDs) {
            let some = sorted[start..<min(start + mostIDs, sorted.count)].joined(separator: ",")
            let more = [
                URLQueryItem(name: "threadIds", value: some),
                // An older server doesn't know about ids, and would send all it has.
                URLQueryItem(name: "limit", value: String(mostIDs)),
            ]
            threads += try await read(query + more).filter { ids.contains($0.id) }
        }
        return threads
    }
}
