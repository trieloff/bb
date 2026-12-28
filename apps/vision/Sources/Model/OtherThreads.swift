import Foundation
import Observation

/// Threads the list leaves out, as it does nearly all that were archived. Each is read
/// once something on show names it.
@MainActor
@Observable
final class OtherThreads {
    private(set) var threads: [String: ThreadSummary] = [:]
    /// Those the server doesn't have.
    private(set) var gone: Set<String> = []
    @ObservationIgnored private var session: ServerSession?
    @ObservationIgnored private var reading: Set<String> = []

    func attach(_ session: ServerSession?) {
        self.session = session
        (threads, gone, reading) = ([:], [], [])
    }

    func read(_ id: String, in projects: [ProjectSummary]) async {
        guard let session, threads[id] == nil, !gone.contains(id), reading.insert(id).inserted
        else { return }
        let call = ThreadBoard.Request(method: "GET", path: "threads/\(id)")
        do {
            let data = try await ThreadBoard.send(call, session)
            let thread = try JSONDecoder().decode(SidebarBootstrap.Thread.self, from: data)
            guard session === self.session else { return }
            let project = projects.first { $0.id == thread.projectId }
            threads[id] = thread.summary(projectName: project?.name ?? "", at: .now)
        } catch {
            guard session === self.session else { return }
            if (error as? ThreadBoard.RequestFailure)?.isMissing == true { gone.insert(id) }
        }
        reading.remove(id)
    }
}

extension ThreadBoard {
    /// Also one that isn't in the list, if it was read.
    func anyThread(_ id: String) -> ThreadSummary? { thread(id) ?? others.threads[id] }

    /// Reads those that aren't in the list. It goes on if what asked for it goes, as others
    /// that want the same meanwhile count on it.
    func readThreads(_ ids: [String]) {
        guard hasLoaded else { return }
        let ids = ids.filter { thread($0) == nil }
        guard !ids.isEmpty else { return }
        Task { for id in ids { await others.read(id, in: projects) } }
    }
}
