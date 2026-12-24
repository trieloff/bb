import Foundation

/// What the overview shows of one coordinator's project, or, on a server
/// without the Decisions plugin, of any project with something going on.
struct Station: Identifiable, Hashable, Sendable {
    /// Whether it's a draft shows in the shape of a pull request, and whether it
    /// fails in the colour and the shape both.
    struct Pull: Hashable, Sendable {
        let isDraft: Bool
        let isFailing: Bool

        fileprivate var rank: Int { (isDraft ? 2 : 0) + (isFailing ? 0 : 1) }
    }

    /// Something an agent wants to know, and the thread to answer it in.
    struct Question: Hashable, Identifiable {
        let threadID, projectID: String
        let itemID: String
        let text: String
        /// Whether it's on the thread's card. The others are in its message box.
        let isOnCard: Bool

        var id: [String] { [threadID, itemID] }
    }

    /// The coordinator's thread, or the project.
    let id: String
    let title: String
    /// The coordinator's own thread.
    var thread: ThreadSummary?
    var coordinator: Coordinator?
    /// The project's other threads, the most urgent first.
    var workers: [ThreadSummary] = []
    var pulls: [Pull] = []
    var questions = 0
    var issues = 0
    /// Issues closed on an average day, or threads done with.
    var throughput = 0.0

    var state: ThreadSummary.State { thread?.state ?? workers.first?.state ?? .idle }

    /// Without any of these there is nothing to see. A report nobody read is the
    /// normal state of a coordinator.
    var isActive: Bool {
        let threads = [thread].compactMap { $0 } + workers
        return questions > 0 || !pulls.isEmpty || throughput >= 0.5
            || threads.contains { $0.state != .idle && $0.state != .unread }
    }

    /// What `questions` counts, as far as it's known.
    @MainActor
    func asked(on board: ThreadBoard) -> [Question] {
        asked(
            in: board.inbox ?? DecisionInbox(),
            isPersonal: board.projects.contains { $0.id == thread?.projectID && $0.isPersonal },
            card: board.card)
    }

    func asked(
        in inbox: DecisionInbox, isPersonal: Bool, card: (String) -> DecisionInbox.Card?
    ) -> [Question] {
        guard let thread else { return [] }
        let others = isPersonal ? workers.filter { $0.projectID == thread.projectID } : []
        return ([thread] + others).flatMap { asker in
            let inquiries = inbox.inquiries.filter { $0.subject.id == asker.id }
            let items = card(asker.id)?.items(.question) ?? []
            func question(_ id: String, _ text: String, isOnCard: Bool) -> Question {
                Question(
                    threadID: asker.id, projectID: asker.projectID, itemID: id, text: text,
                    isOnCard: isOnCard)
            }
            return inquiries.flatMap(\.questions).map { question($0.id, $0.prompt, isOnCard: false) }
                + items.filter { $0.state == .open }.map { question($0.id, $0.text, isOnCard: true) }
        }
    }

    /// The pull requests fail in some number, but which ones isn't known. They're
    /// told apart from the first open one on.
    static func pulls(open: Int, draft: Int, failing: Int) -> [Pull] {
        (0..<(open + draft)).map { Pull(isDraft: $0 >= open, isFailing: $0 < failing) }
    }

    /// In the order of the list: the pinned coordinators, then by difficulty.
    @MainActor
    static func stations(of board: ThreadBoard) -> [Station] {
        guard let decisions = board.decisions else { return projects(of: board) }
        let shelves = ThreadShelves(
            projects: board.projects, settled: [], decisions: decisions, arrivals: board.arrivals,
            at: board.time)
        let coordinators = shelves.sections
            .filter { $0.shelf == .pinned || $0.shelf.isOfCoordinators }
            .flatMap(\.groups).flatMap(\.families).map(\.thread)
            .compactMap { thread in decisions.coordinators[thread.id].map { (thread, $0) } }
        let owned = Set(coordinators.map(\.0.projectID))
        return coordinators.map { thread, coordinator in
            // The personal project's coordinator looks after everything that
            // has none of its own.
            let isPersonal = board.projects.contains { $0.id == thread.projectID && $0.isPersonal }
            let workers = board.threads.filter {
                decisions.coordinators[$0.id] == nil
                    && ($0.projectID == thread.projectID
                        || isPersonal && !owned.contains($0.projectID))
            }
            return Station(thread, coordinator, workers: workers)
        }
        .filter(\.isActive)
    }

    init(_ thread: ThreadSummary, _ coordinator: Coordinator, workers: [ThreadSummary]) {
        self.init(id: thread.id, title: Self.title(thread.title))
        self.thread = thread
        self.coordinator = coordinator
        self.workers = Self.sorted(workers)
        questions = coordinator.openQuestions
        if let metrics = coordinator.metrics {
            pulls = Self.pulls(
                open: metrics.open, draft: metrics.draft, failing: metrics.failing)
            issues = metrics.issues
            throughput = metrics.closedPerDay
        } else {
            if let archived = coordinator.archivedPulls {
                pulls = Self.pulls(open: archived.open, draft: archived.draft, failing: 0)
            }
            throughput = coordinator.threadsPerDay ?? 0
        }
    }

    private init(id: String, title: String) {
        self.id = id
        self.title = title
    }

    @MainActor
    private static func projects(of board: ThreadBoard) -> [Station] {
        board.projects.compactMap { project in
            var station = Station(id: project.id, title: project.name)
            station.workers = sorted(project.threads)
            // Threads that share a branch have its pull request in common.
            let pulls = Set(project.threads.flatMap { board.pullRequests(of: $0) })
            for pull in pulls where pull.state == .open || pull.state == .draft {
                station.pulls.append(
                    Pull(isDraft: pull.state == .draft, isFailing: pull.status?.tone == .problem))
            }
            station.pulls.sort { $0.rank < $1.rank }
            return station.isActive ? station : nil
        }
    }

    private static func sorted(_ threads: [ThreadSummary]) -> [ThreadSummary] {
        threads.sorted { ($0.state, $1.updatedAt, $0.id) < ($1.state, $0.updatedAt, $1.id) }
    }

    /// Among coordinators, that they are ones goes without saying.
    static func title(_ title: String) -> String {
        let suffix = " coordinator"
        guard title.lowercased().hasSuffix(suffix) else { return title }
        return String(title.dropLast(suffix.count))
    }

    /// What gets done on an average day, as a number to read.
    var pace: String { throughput.formatted(.number.precision(.fractionLength(0...1))) }

    /// Everything the tower shows, in words.
    var summary: String {
        func count(_ value: Int, _ one: String, _ many: String) -> String? {
            value == 0 ? nil : "\(value) \(value == 1 ? one : many)"
        }
        let failing = pulls.count(where: \.isFailing)
        let running = workers.count { $0.state == .running }
        var parts = [
            count(questions, "open question", "open questions"),
            count(pulls.count, "pull request", "pull requests"),
        ]
        if failing > 0 { parts.append("\(failing) failing") }
        parts.append(count(issues, "open issue", "open issues"))
        if throughput > 0 { parts.append("\(pace) done a day") }
        parts.append(count(running, "thread running", "threads running"))
        return parts.compactMap { $0 }.joined(separator: ", ")
    }
}
