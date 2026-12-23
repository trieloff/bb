import Foundation
import Observation

/// The active server's threads, kept fresh while a window shows them.
@MainActor
@Observable
final class ThreadBoard {
    private(set) var projects: [ProjectSummary] = []
    private(set) var hasLoaded = false
    private(set) var failure: String?
    /// Empty for a server without the Decisions plugin.
    private(set) var decisions = Decisions()

    @ObservationIgnored private var session: ServerSession?
    @ObservationIgnored private var polling: Task<Void, Never>?
    @ObservationIgnored private var viewers = 0
    @ObservationIgnored private var loading: Task<Void, Never>?

    /// When to ask the plugin again.
    @ObservationIgnored private var nextDecisions = ContinuousClock.now

    private static let interval: Duration = .seconds(10)
    private static let decisionsInterval: Duration = .seconds(30)
    /// How long a server without the plugin isn't asked about it.
    private static let decisionsPause: Duration = .seconds(300)

    var threads: [ThreadSummary] { projects.flatMap(\.threads) }

    /// The threads doing or needing something, the most urgent first.
    var live: [ThreadSummary] {
        threads.filter(\.isLive).sorted {
            ($0.state, $1.updatedAt) < ($1.state, $0.updatedAt)
        }
    }

    func attach(_ session: ServerSession?) {
        guard session !== self.session else { return }
        self.session = session
        loading?.cancel()
        loading = nil
        projects = []
        decisions = Decisions()
        nextDecisions = .now
        hasLoaded = false
        failure = nil
        actionFailure = nil
        clearUndo()
        if viewers > 0 { Task { await refresh() } }
    }

    /// Reads the list on a timer while `viewers` views show it.
    func watch() async {
        viewers += 1
        defer {
            viewers -= 1
            if viewers == 0 {
                polling?.cancel()
                polling = nil
            }
        }
        if polling == nil {
            polling = Task { [weak self] in
                while !Task.isCancelled {
                    await self?.refresh()
                    try? await Task.sleep(for: Self.interval)
                }
            }
        }
        // Lasts as long as the view's task.
        while !Task.isCancelled { try? await Task.sleep(for: .seconds(3600)) }
    }

    /// Reads everything again, the plugin included.
    func refreshAll() async {
        nextDecisions = .now
        await refresh()
    }

    func refresh() async {
        if let loading {
            await loading.value
            return
        }
        let task = Task { await load() }
        loading = task
        await task.value
        if loading == task { loading = nil }
    }

    private func load() async {
        guard let session else { return }
        await session.prepare()
        guard session.state == .ready, session === self.session, !Task.isCancelled else { return }
        do {
            async let decisions = isDecisionsDue ? Self.decisions(session) : nil
            let bootstrap = try await Self.fetch(session)
            let answer = await decisions
            guard session === self.session, !Task.isCancelled else { return }
            if let answer { receive(answer) }
            projects = bootstrap.summaries
            hasLoaded = true
            failure = nil
        } catch is CancellationError {
        } catch {
            guard session === self.session, !Task.isCancelled else { return }
            failure = error.localizedDescription
        }
    }

    // MARK: - The Decisions plugin

    private var isDecisionsDue: Bool { ContinuousClock.now >= nextDecisions }

    private func receive(_ answer: Result<Decisions, any Error>) {
        switch answer {
        case .success(let decisions):
            if decisions != self.decisions { self.decisions = decisions }
            nextDecisions = .now + Self.decisionsInterval
        case .failure(let error):
            let isMissing = (error as? RequestFailure)?.status == 404
            // A server out of reach for a moment still has its coordinators.
            if isMissing { decisions = Decisions() }
            nextDecisions =
                .now
                + (isMissing || error is DecodingError
                    ? Self.decisionsPause : Self.decisionsInterval)
        }
    }

    private static func decisions(_ session: ServerSession) async -> Result<Decisions, any Error> {
        do {
            async let coordinators = send(rpc("listCoordinators"), session)
            async let lifecycle = send(rpc("listLifecycle"), session)
            return .success(
                Decisions(
                    coordinators: try DecisionsAnswer.coordinators(try await coordinators),
                    snoozes: try DecisionsAnswer.snoozes(try await lifecycle)))
        } catch {
            return .failure(error)
        }
    }

    nonisolated static func rpc(_ method: String, _ input: [String: String] = [:]) -> Request {
        Request(
            method: "POST", path: "\(DecisionsAnswer.plugin)/\(method)",
            body: try? JSONEncoder().encode(input))
    }

    // MARK: - Changing threads

    /// What a thread's menu does on the server.
    enum Action: Equatable, Sendable {
        case markRead, markUnread, pin, unpin, regenerateTitle, archive, unarchive, wake
        case rename(String)
        case delete
    }

    /// Threads just archived, for a short while so they can be brought back.
    struct Archived: Equatable, Sendable {
        let title: String
        let threadIDs: [String]
    }

    private(set) var archived: Archived?
    var actionFailure: String?
    @ObservationIgnored private var archivedExpiry: Task<Void, Never>?
    private static let undoTime: Duration = .seconds(10)

    /// Whether the server did it. The list shows the result either way.
    @discardableResult
    func perform(_ action: Action, on thread: ThreadSummary) async -> Bool {
        guard let session else { return false }
        do {
            let data = try await Self.send(Self.request(action, threadID: thread.id), session)
            if action == .wake { nextDecisions = .now }
            if action == .archive {
                offerUndo(
                    Archived(title: thread.title, threadIDs: Self.archivedIDs(data) ?? [thread.id]))
            }
        } catch is CancellationError {
            return false
        } catch {
            actionFailure = error.localizedDescription
            await reload()
            return false
        }
        await reload()
        return true
    }

    /// How many more threads archiving or deleting this one takes along.
    func childCount(of thread: ThreadSummary, for action: Action) async -> Int? {
        struct Summary: Decodable {
            let nonDeletedChildCount: Int
            let unarchivedDescendantCount: Int
        }
        guard let session else { return nil }
        do {
            let data = try await Self.send(
                Request(method: "GET", path: "threads/\(thread.id)/child-summary"), session)
            let summary = try JSONDecoder().decode(Summary.self, from: data)
            return action == .delete
                ? summary.nonDeletedChildCount : summary.unarchivedDescendantCount
        } catch {
            actionFailure = error.localizedDescription
            return nil
        }
    }

    func undoArchive() async {
        guard let session, let archived else { return }
        clearUndo()
        do {
            // Children first, as the web app does.
            for id in archived.threadIDs.reversed() {
                _ = try await Self.send(Self.request(.unarchive, threadID: id), session)
            }
        } catch {
            actionFailure = error.localizedDescription
        }
        await reload()
    }

    private func offerUndo(_ archived: Archived) {
        archivedExpiry?.cancel()
        self.archived = archived
        archivedExpiry = Task { [weak self] in
            try? await Task.sleep(for: Self.undoTime)
            if !Task.isCancelled { self?.archived = nil }
        }
    }

    private func clearUndo() {
        archivedExpiry?.cancel()
        archived = nil
    }

    /// Reads the list again even if a read that began earlier still runs.
    private func reload() async {
        if let loading { await loading.value }
        await refresh()
    }

    nonisolated static func archivedIDs(_ data: Data) -> [String]? {
        struct Answer: Decodable { let archivedThreadIds: [String] }
        return try? JSONDecoder().decode(Answer.self, from: data).archivedThreadIds
    }

    // MARK: - Requests

    struct Request: Equatable, Sendable {
        let method: String
        let path: String
        var body: Data?
    }

    nonisolated static func request(_ action: Action, threadID: String) -> Request {
        let thread = "threads/\(threadID)"
        return switch action {
        case .markRead: Request(method: "POST", path: "\(thread)/read")
        case .markUnread: Request(method: "POST", path: "\(thread)/unread")
        case .pin: Request(method: "POST", path: "\(thread)/pin")
        case .unpin: Request(method: "POST", path: "\(thread)/unpin")
        case .regenerateTitle: Request(method: "POST", path: "\(thread)/title/regenerate")
        case .archive: Request(method: "POST", path: "\(thread)/archive-all")
        case .unarchive: Request(method: "POST", path: "\(thread)/unarchive")
        case .wake: rpc("unsnooze", ["threadId": threadID])
        case .rename(let title):
            Request(method: "PATCH", path: thread, body: try? JSONEncoder().encode(["title": title]))
        case .delete:
            // The person confirmed the children too: the dialog counted them.
            Request(
                method: "DELETE", path: thread,
                body: try? JSONEncoder().encode(["childThreadsConfirmed": true]))
        }
    }

    struct RequestFailure: Error, LocalizedError {
        let status: Int
        var detail: String?
        var errorDescription: String? {
            status == 401
                ? "Sign in on the page first."
                : detail ?? "The server answered HTTP \(status)."
        }
    }

    private static func fetch(_ session: ServerSession) async throws -> SidebarBootstrap {
        let data = try await send(Request(method: "GET", path: "sidebar-bootstrap"), session)
        return try await Task.detached { try JSONDecoder().decode(SidebarBootstrap.self, from: data) }
            .value
    }

    private static func send(_ call: Request, _ session: ServerSession) async throws -> Data {
        await session.prepare()
        var request = URLRequest(
            url: session.profile.serverURL.appending(path: "api/v1/\(call.path)"))
        request.httpMethod = call.method
        request.httpBody = call.body
        request.httpShouldHandleCookies = false
        request.timeoutInterval = 20
        if call.method != "GET" {
            request.setValue("application/json", forHTTPHeaderField: "content-type")
        }
        if let cookies = await session.cookieHeader() {
            request.setValue(cookies, forHTTPHeaderField: "cookie")
        }
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            struct Answer: Decodable { let message: String? }
            throw RequestFailure(
                status: status,
                detail: (try? JSONDecoder().decode(Answer.self, from: data))?.message)
        }
        return data
    }
}
