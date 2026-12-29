import Foundation
import Observation

/// Looks for what the person types, in several places at once. What's typed may
/// be private, so it's never logged and no message of a failure repeats it.
@MainActor
@Observable
final class Searcher {
    struct Query: Equatable, Sendable {
        var text = ""
        var tokens: [SearchToken] = []
        /// Which threads count: all, or only open, snoozed or settled ones.
        var scope = AppPlaces.Scope.all

        var isEmpty: Bool { text.isEmpty }
        var isNarrow: Bool { !tokens.isEmpty || scope != .all }

        init(
            _ text: String, tokens: [SearchToken] = [], scope: AppPlaces.Scope = .all
        ) {
            self.text = text.trimmingCharacters(in: .whitespacesAndNewlines)
            self.tokens = tokens
            self.scope = scope
        }
    }

    enum Part: Equatable {
        /// `last` is what the query before found, until this one has an answer.
        case looking(last: Found?)
        case found(Found)
        case failed(String)

        var found: Found? {
            switch self {
            case .looking(let last): last
            case .found(let found): found
            case .failed: nil
            }
        }

        var isLooking: Bool { if case .looking = self { true } else { false } }
    }

    /// What's there to show for each kind; one that can't have any is left out.
    private(set) var parts: [FindingKind: Part] = [:]
    /// What the parts are about.
    private(set) var query = Query("")
    /// What may be meant by it. They only change together with the threads found: whatever
    /// comes later would push those away from under the finger, and is left out.
    private(set) var suggestions: [Suggestion] = []

    @ObservationIgnored private var asking: Task<Void, Never>?
    /// What there is to suggest until the threads are found.
    @ObservationIgnored private var answered: [Suggestion] = []

    #if DEBUG
        /// Tests don't wait as long.
        @ObservationIgnored var pause: Duration = .milliseconds(300)
    #else
        private let pause: Duration = .milliseconds(300)
    #endif

    typealias Send = @Sendable (ThreadBoard.Request) async throws -> Data

    /// What completes the letters typed.
    typealias Suggest = @MainActor (String) async -> [Suggestion]

    /// Finds projects by their names, without asking the server.
    typealias FindProjects = @MainActor (String) async -> [Finding]

    /// What bb and its plugin have in their lists already.
    struct Known: Sendable {
        var threads: [ThreadSummary] = []
        /// The names of projects by their id.
        var names: [String: String] = [:]
        /// Threads with the pull requests of their branches.
        var pulls: [(thread: ThreadSummary, pull: PullRequest)] = []
        /// Nil without the plugin.
        var decisions: Decisions?
        var time = Date.now

        func shelf(of thread: ThreadSummary) -> ThreadShelf {
            if thread.archivedAt != nil { return .settled }
            return decisions.map { ThreadShelves.shelf(of: thread, $0, at: time) } ?? .now
        }
    }

    /// Whether everything answered, and nothing was found.
    var foundNothing: Bool {
        !parts.isEmpty
            && parts.values.allSatisfy {
                if case .found(let found) = $0 { found.items.isEmpty && found.remark == nil } else { false }
            }
    }

    /// Has the same query ask anew.
    func forget() { query = Query("") }

    /// Ends when all places answered. A letter typed meanwhile cancels it.
    func search(
        for query: Query, known: Known, suggest: Suggest? = nil, projects find: FindProjects? = nil, send: Send?
    ) async {
        guard !query.isEmpty, let send else {
            asking?.cancel()
            self.query = query
            parts = [:]
            suggestions = []
            return
        }
        // Coming back to it from a thread isn't another search.
        if query == self.query, !parts.isEmpty, !parts.values.contains(where: \.isLooking) { return }
        let find = Self.hasProjects(query) ? find : nil
        let kinds = (find == nil ? [] : [.projects]) + Self.kinds(for: query)
        // Leaves what was found in place, so nothing moves with every letter.
        parts = Dictionary(
            uniqueKeysWithValues: kinds.map { ($0, .looking(last: parts[$0]?.found)) })
        ask(for: query, suggest)
        do { try await Task.sleep(for: pause) } catch { return }
        self.query = query
        let projects = Task { await find?(query.text) ?? [] }
        await withTaskGroup(of: Void.self) { group in
            if find != nil { group.addTask { await self.placeProjects(projects) } }
            group.addTask { await self.findThreads(query, known, projects, send) }
            if kinds.contains(.work) { group.addTask { await self.findWork(query, known, send) } }
            if kinds.contains(.files) { group.addTask { await self.findFiles(query, known, send) } }
        }
    }

    /// Begins before the search does, to be there in time.
    private func ask(for query: Query, _ suggest: Suggest?) {
        asking?.cancel()
        answered = []
        // How many threads have it is only known for all of them.
        guard let suggest, !query.isNarrow else { return }
        asking = Task {
            do { try await Task.sleep(for: pause / 2) } catch { return }
            let all = await suggest(query.text)
            guard !Task.isCancelled else { return }
            let topic = all.first { $0.topic != nil }
            let others = all.filter {
                $0.topic == nil && $0.text.localizedCaseInsensitiveCompare(query.text) != .orderedSame
            }
            answered = [topic].compactMap(\.self) + others.prefix(3)
        }
    }

    private static func kinds(for query: Query) -> [FindingKind] {
        // The server wants two letters.
        guard query.text.count > 1 else { return [.threads] }
        // Only threads are open, snoozed or settled.
        guard query.scope == .all else { return [.threads, .messages] }
        // Nothing says when a file was changed, or whether one was read.
        let isAboutThreads = query.tokens.contains(.unread)
        let hasTime = isAboutThreads || query.tokens.contains(.week)
        return FindingKind.allCases.filter {
            switch $0 {
            case .projects: false
            case .threads, .messages: true
            case .work: !isAboutThreads
            case .files: !hasTime
            }
        }
    }

    /// A project has no other in it, and none of its own is snoozed or settled.
    private static func hasProjects(_ query: Query) -> Bool {
        guard query.scope == .all || query.scope == .open else { return false }
        return !query.tokens.contains {
            switch $0 {
            case .project, .coordinator: true
            case .week, .unread, .topic: false
            }
        }
    }

    /// They're found first and stand above all the rest, so with others on show they come together
    /// with the threads.
    private func placeProjects(_ projects: Task<[Finding], Never>) async {
        let items = await projects.value
        if parts[.threads] == .looking(last: nil) { receive(Found(items: items), for: .projects) }
    }

    /// The threads, and with them the projects, which stand for their coordinators.
    private func receive(threads: Found, with projects: [Finding]) {
        if parts[.projects] != nil { receive(Found(items: projects), for: .projects) }
        let coordinators = Set(projects.compactMap(\.coordinatorID))
        var threads = threads
        threads.items.removeAll { finding in finding.thread.map { coordinators.contains($0.id) } ?? false }
        receive(threads, for: .threads)
    }

    /// Nothing but the latest search may say what was found.
    private func receive(_ found: Found?, for kind: FindingKind) {
        guard !Task.isCancelled else { return }
        parts[kind] = found.map(Part.found)
        if kind == .threads { placeSuggestions() }
    }

    private func placeSuggestions() {
        asking?.cancel()
        suggestions = answered
    }

    private func fail(_ kind: FindingKind, _ error: any Error) {
        guard !Task.isCancelled, !(error is CancellationError) else { return }
        parts[kind] = .failed(Self.words(for: error))
        if kind == .threads { placeSuggestions() }
    }

    static func words(for error: any Error) -> String {
        switch error {
        case let failure as ThreadBoard.RequestFailure: failure.localizedDescription
        case let failure as URLError where failure.code == .timedOut: "That took too long."
        case is URLError: "Can't reach bb."
        default: "The server's answer made no sense."
        }
    }

    // MARK: - Threads and messages

    private func findThreads(
        _ query: Query, _ known: Known, _ projects: Task<[Finding], Never>, _ send: @escaping Send
    ) async {
        guard query.text.count > 1 else {
            receive(threads: Self.titles(query, known), with: await projects.value)
            return
        }
        let request = ThreadBoard.Request(
            method: "GET", path: "threads/search",
            query: [
                URLQueryItem(name: "query", value: query.text),
                URLQueryItem(name: "limitPerGroup", value: "50"),
            ])
        do {
            let hits = try await Self.read(ThreadHits.self, from: try await send(request))
            let found = hits.found(
                words: MarkedText.words(in: query.text), names: known.names, at: known.time
            ) { threads in
                let sieve = ThreadSieve(query.tokens, among: known.threads + threads, at: known.time)
                return { sieve.leaves($0) && query.scope.has(known.shelf(of: $0)) }
            }
            receive(threads: found.threads, with: await projects.value)
            receive(found.messages, for: .messages)
        } catch let failure as ThreadBoard.RequestFailure where failure.status == 404 {
            // An older server only has the list.
            receive(threads: Self.titles(query, known), with: await projects.value)
            receive(nil, for: .messages)
        } catch {
            if parts[.projects] != nil { receive(Found(items: await projects.value), for: .projects) }
            fail(.threads, error)
            fail(.messages, error)
        }
    }

    /// The threads of the list by their names.
    private static func titles(_ query: Query, _ known: Known) -> Found {
        let sieve = ThreadSieve(query.tokens, among: known.threads, at: known.time)
        let words = MarkedText.words(in: query.text)
        let threads = known.threads.filter { thread in
            sieve.leaves(thread) && query.scope.has(known.shelf(of: thread))
                && words.allSatisfy { thread.title.localizedStandardContains($0) }
        }
        return Found(
            items: threads.sorted { $0.attentionAt > $1.attentionAt }
                .map { .thread($0, title: MarkedText($0.title, words: words)) })
    }

    // MARK: - Pull requests and issues

    private struct WorkInput: Encodable {
        let query: String
        let limit = 30
    }

    private func findWork(_ query: Query, _ known: Known, _ send: @escaping Send) async {
        let words = MarkedText.words(in: query.text)
        do {
            let request = ThreadBoard.rpc("searchWork", WorkInput(query: String(query.text.prefix(200))))
            let answer = try PluginAnswer.result(WorkAnswer.self, try await send(request))
            let items = Self.sift(answer.results, query, known)
            receive(
                Found(
                    items: items.map { .work($0, title: MarkedText($0.title, words: words)) },
                    isCapped: answer.capped, remark: answer.failure), for: .work)
        } catch let failure as ThreadBoard.RequestFailure where failure.status == 404 {
            // Without the plugin, or with one that can't search yet, there are
            // the ones of the threads.
            let items = Self.sift(Self.pulls(words, known), query, known)
            let found = Found(items: items.map { .work($0, title: MarkedText($0.title, words: words)) })
            receive(items.isEmpty ? nil : found, for: .work)
        } catch {
            fail(.work, error)
        }
    }

    private static func pulls(_ words: [String], _ known: Known) -> [WorkHit] {
        var urls: Set<URL> = []
        return known.pulls.filter { _, pull in
            words.allSatisfy {
                pull.title.localizedStandardContains($0)
                    || [String(pull.number), "#\(pull.number)"].contains($0)
            } && urls.insert(pull.url).inserted
        }.map { WorkHit($1, of: $0) }
    }

    /// Of a project or coordinator are the ones a thread there works on.
    private static func sift(_ items: [WorkHit], _ query: Query, _ known: Known) -> [WorkHit] {
        let sieve = ThreadSieve(query.tokens, among: known.threads, at: known.time)
        guard !query.tokens.isEmpty else { return items }
        let isWeek = query.tokens.contains(.week)
        let others = query.tokens.filter { $0 != .week }
        let family = ThreadSieve(others, among: known.threads, at: known.time)
        let threads = Dictionary(known.threads.map { ($0.id, $0) }) { first, _ in first }
        // A repository belongs to a project if one of its threads works there.
        let repos = Set(known.pulls.filter { family.leaves($0.thread) }.compactMap { $0.pull.url.repo })
        return items.filter { item in
            if isWeek, item.date.map({ $0 < sieve.weekStart }) ?? true { return false }
            guard !others.isEmpty else { return true }
            if let thread = item.threadId.flatMap({ threads[$0] }) { return family.leaves(thread) }
            guard sieve.coordinatorID == nil, sieve.threadIDs == nil else { return false }
            return repos.contains(item.repo.lowercased())
        }
    }

    // MARK: - Files

    private func findFiles(_ query: Query, _ known: Known, _ send: @escaping Send) async {
        let sieve = ThreadSieve(query.tokens, among: known.threads, at: known.time)
        let places = FilePlace.latest(
            among: known.threads.filter { $0.archivedAt == nil && sieve.leaves($0) })
        guard !places.isEmpty else {
            receive(nil, for: .files)
            return
        }
        let limit = 30
        let answers = await withTaskGroup(
            of: (Int, Result<PathsAnswer, any Error>).self
        ) { group in
            for (index, place) in places.enumerated() {
                group.addTask {
                    do {
                        let data = try await send(place.request(for: query.text, limit: limit))
                        return (index, .success(try await Self.read(PathsAnswer.self, from: data)))
                    } catch {
                        return (index, .failure(error))
                    }
                }
            }
            var all: [(Int, Result<PathsAnswer, any Error>)] = []
            for await answer in group { all.append(answer) }
            return all.sorted { $0.0 < $1.0 }
        }
        var hits: [FileHit] = []
        var found = Found()
        var failure: (any Error)?
        for (index, answer) in answers {
            let place = places[index]
            switch answer {
            case .success(let answer):
                found.places.append(place.projectName)
                found.isCapped = found.isCapped || answer.truncated
                hits += answer.paths.filter { $0.kind == "file" }.map {
                    FileHit(place: place, path: $0.path, positions: $0.positions, score: $0.score)
                }
            case .failure(let error): failure = error
            }
        }
        // A workspace that's gone doesn't take the others along.
        if found.places.isEmpty, let failure {
            fail(.files, failure)
            return
        }
        found.items = hits.enumerated()
            .sorted { ($1.element.score, $0.offset) < ($0.element.score, $1.offset) }
            .map { .file($0.element) }
        receive(found, for: .files)
    }

    private nonisolated static func read<Answer: Decodable & Sendable>(
        _ type: Answer.Type, from data: Data
    ) async throws -> Answer {
        try await Task.detached { try JSONDecoder().decode(type, from: data) }.value
    }
}

extension AppPlaces.Scope {
    /// Whether it has the threads of a shelf.
    func has(_ shelf: ThreadShelf) -> Bool {
        switch self {
        case .open: shelf.parking == nil
        case .snoozed: shelf.parking == .snoozed
        case .settled: shelf.parking == .settled
        case .all, .unread, .project: true
        }
    }
}

extension FilePlace {
    fileprivate func request(for text: String, limit: Int) -> ThreadBoard.Request {
        var query = [
            URLQueryItem(name: "query", value: text),
            URLQueryItem(name: "limit", value: String(limit)),
            URLQueryItem(name: "includeFiles", value: "true"),
            URLQueryItem(name: "includeDirectories", value: "false"),
        ]
        if let environmentID {
            query.append(URLQueryItem(name: "environmentId", value: environmentID))
        }
        return ThreadBoard.Request(method: "GET", path: "projects/\(projectID)/paths", query: query)
    }
}

extension WorkHit {
    fileprivate init(_ pull: PullRequest, of thread: ThreadSummary) {
        kind = .pull
        repo = pull.url.repo ?? ""
        number = pull.number
        title = pull.title
        state =
            switch pull.state {
            case .open: .open
            case .draft: .draft
            case .merged: .merged
            case .closed: .closed
            }
        checks = Checks(rawValue: pull.checks.state)
        url = pull.url
        updatedAt = nil
        threadId = thread.id
        inMergeQueue = pull.isQueued
    }
}

extension URL {
    /// "owner/name" of a page on GitHub.
    fileprivate var repo: String? {
        let parts = pathComponents.dropFirst().prefix(2)
        return parts.count == 2 ? parts.joined(separator: "/").lowercased() : nil
    }
}
