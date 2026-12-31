import Foundation
import Observation

/// The active server's threads, kept fresh while a window shows them.
@MainActor
@Observable
final class ThreadBoard {
    private(set) var projects: [ProjectSummary] = []
    private(set) var hasLoaded = false
    private(set) var failure: String?
    /// The pull requests of the threads' environments.
    private(set) var pullRequests: [String: PullRequest] = [:]
    /// Nil for a server without the Decisions plugin.
    private(set) var decisions: Decisions?
    /// Whether the server said who its coordinators are, or that it has none.
    private(set) var knowsCoordinators = false
    /// The families that show their members. The plugin keeps this, so every
    /// device has the same ones open.
    private(set) var openFamilies: Set<String> = []
    private(set) var arrivals = ShelfArrivals()
    /// What the list goes by to tell ages and who has woken.
    private(set) var time = Date.now
    /// What waits for the person; nil for a server without the plugin.
    private(set) var inbox: DecisionInbox?
    /// The cards on show that the inbox leaves out, as it does those of a thread
    /// the person snoozed.
    private(set) var otherCards: [String: DecisionInbox.Card] = [:]
    /// What the server is being told about the entries of threads.
    let cardCalls = CardCalls()

    /// All that waits, in one order, and the answers to it.
    let desk = AttentionDesk()
    let designs = DesignDesk()
    /// Those on cards.
    let recordings = Recordings()
    /// What rows say besides.
    let news = ThreadNews()
    /// What threads are known by.
    let covers = ThreadCovers()
    /// For a server that has no covers.
    @ObservationIgnored let finder = PictureFinder()
    /// All that was open in the last week.
    let water = ThreadWater()
    /// Those the list leaves out.
    let others = OtherThreads()
    /// What they're about.
    let topics = ThreadTopics()
    /// When automations are due.
    let agenda = Agenda()
    /// What the message box doesn't let be corrected.
    let words = ThreadWords()
    let projectPictures = ProjectPictures()

    @ObservationIgnored private(set) var session: ServerSession?
    /// Whether the server keeps all that waits in one queue.
    @ObservationIgnored private(set) var hasQueue = false
    @ObservationIgnored private var polling: Task<Void, Never>?
    /// How many views show the list, and how many only what waits.
    @ObservationIgnored private var viewers = 0
    @ObservationIgnored private var inboxViewers = 0
    /// The threads whose card is on show, once for each view.
    @ObservationIgnored private var cardsOnShow: [ThreadReference] = []
    @ObservationIgnored private var loading: Task<Void, Never>?
    /// Families being opened or folded on the server, and how many were. An
    /// answer from before the latest is out of date.
    @ObservationIgnored private var foldsUnderWay = 0
    @ObservationIgnored private var foldsMade = 0
    @ObservationIgnored private var pinning: Task<Void, Never>?
    @ObservationIgnored private var pinsUnderWay = 0
    @ObservationIgnored private var pinsMade = 0
    /// Up to when threads were read, as their conversations heard, and when they did. An
    /// answer from before that is out of date.
    @ObservationIgnored private var reads: [String: (upTo: Date, time: ContinuousClock.Instant)] = [:]
    /// How often the first list of coordinators was lost.
    @ObservationIgnored private var losses = 0

    /// When to ask the plugin again.
    @ObservationIgnored private var nextDecisions = ContinuousClock.now
    @ObservationIgnored private var nextInbox = ContinuousClock.now
    @ObservationIgnored private var nextQueue = ContinuousClock.now
    @ObservationIgnored private var nextPullRequests = ContinuousClock.now

    private static let interval: Duration = .seconds(10)
    private static let decisionsInterval: Duration = .seconds(30)
    /// How long a server without the plugin isn't asked about it.
    private static let decisionsPause: Duration = .seconds(300)

    var threads: [ThreadSummary] { projects.flatMap(\.threads) }

    var unreadCoordinators: Int {
        guard let decisions else { return 0 }
        return threads.count { decisions.hasNews($0, at: time) }
    }

    func thread(_ id: String) -> ThreadSummary? {
        threads.first { $0.id == id } ?? decisions?.settled.first { $0.id == id }
    }

    func pullRequests(of thread: ThreadSummary) -> [PullRequest] {
        var urls: Set<URL> = []
        return thread.environmentIDs.compactMap { pullRequests[$0] }
            .filter { urls.insert($0.url).inserted }
    }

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
        pullRequests = [:]
        decisions = nil
        openFamilies = []
        arrivals = ShelfArrivals()
        nextDecisions = .now
        nextPullRequests = .now
        inbox = nil
        otherCards = [:]
        nextInbox = .now
        nextQueue = .now
        if let session {
            desk.attach { try await Self.send($0, session) }
        } else {
            desk.attach(nil)
        }
        news.attach(session)
        covers.attach(session)
        finder.attach(session?.profile.id)
        water.attach(session)
        others.attach(session)
        agenda.attach(session)
        projectPictures.attach(session)
        topics.attach(sending, of: session?.profile.id)
        words.attach(sending, of: session?.profile.id)
        cardCalls.clear()
        hasLoaded = false
        knowsCoordinators = false
        reads = [:]
        losses = 0
        failure = nil
        actionFailure = nil
        unsentReplies = [:]
        clearUndo()
        if viewers + inboxViewers > 0 { Task { await poll() } }
    }

    /// Reads the list on a timer while views show it.
    func watch() async {
        viewers += 1
        await follow()
        viewers -= 1
        stopUnwatched()
    }

    /// Reads only what waits, for a view without the list.
    func watchInbox() async {
        inboxViewers += 1
        await follow()
        inboxViewers -= 1
        stopUnwatched()
    }

    /// Lasts as long as the view's task.
    private func follow() async {
        if polling == nil {
            polling = Task { [weak self] in
                while !Task.isCancelled {
                    await self?.poll()
                    try? await Task.sleep(for: self?.pause ?? Self.interval)
                }
            }
        } else if viewers == 1 {
            // Lately only the inbox was read.
            await refresh()
        }
        while !Task.isCancelled { try? await Task.sleep(for: .seconds(3600)) }
    }

    /// The time until the next reading. What's missing altogether comes sooner than news.
    private var pause: Duration {
        guard losses > 0 else { return Self.interval }
        return min(Self.interval, max(.seconds(1), nextDecisions - .now))
    }

    private func stopUnwatched() {
        guard viewers + inboxViewers == 0 else { return }
        polling?.cancel()
        polling = nil
    }

    private func poll() async {
        guard viewers > 0 else {
            await refreshInbox()
            return
        }
        await refresh()
        await refreshCards()
    }

    /// Reads everything again, the plugin included.
    func refreshAll() async {
        nextDecisions = .now
        nextInbox = .now
        nextQueue = .now
        nextPullRequests = .now
        agenda.readSoon()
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
            let isDue = isDecisionsDue
            let arePullsDue = ContinuousClock.now >= nextPullRequests
            let began = ContinuousClock.now
            let folds = foldsMade
            let pins = pinsMade
            async let plugin = isDue ? Self.decisions(session) : nil
            async let inbox = isInboxDue ? Self.inbox(session) : nil
            // The list waits for the first, so that it doesn't move when that comes.
            async let first: Void? = water.water == nil ? water.read() : nil
            let asked = ContinuousClock.now
            async let queue = asked >= nextQueue ? Self.queue(session) : nil
            let bootstrap = try await Self.fetch(session)
            let time = Date.now
            let projects = bootstrap.summaries(at: time)
            let (state, waiting, queued, _) = await (plugin, inbox, queue, first)
            let answer = state.map { $0.map { complete($0, projects) } }
            let latest = (try? answer?.get()) ?? decisions
            let threads = projects.flatMap(\.threads) + (latest?.settled ?? [])
            async let pulls = arePullsDue ? Self.pullRequests(of: threads, session) : nil
            async let open = isDue ? Self.openFamilies(among: threads, session) : nil
            let (newPulls, nowOpen) = await (pulls, open)
            guard session === self.session, !Task.isCancelled else { return }
            if let answer { receive(answer) }
            if let waiting { receive(waiting) }
            if arePullsDue { nextPullRequests = .now + Self.decisionsInterval }
            if let newPulls, newPulls != pullRequests { pullRequests = newPulls }
            if let nowOpen, nowOpen != openFamilies, foldsUnderWay == 0, foldsMade == folds {
                openFamilies = nowOpen
            }
            // What was asked before the person moved a card has it in its old place.
            let isPinLate = pinsUnderWay > 0 || pinsMade != pins
            var placed = isPinLate ? projects.with(self.projects.pins) : projects
            reads = reads.filter { $0.value.time > began }
            for (id, read) in reads { placed.read(id, at: read.upTo) }
            // The list is drawn anew for each of these, so only for a change.
            if placed != self.projects { self.projects = placed }
            if time.timeIntervalSince(self.time) > 30 { self.time = time }
            if let decisions {
                var arrivals = arrivals
                arrivals.follow(threads, decisions, at: time)
                if arrivals != self.arrivals { self.arrivals = arrivals }
            }
            hasLoaded = true
            failure = nil
            receive(queued, asOf: asked)
            let lists = ThreadLists(
                threads: self.threads, decisions: decisions, attention: nil, at: time)
            Task { await news.prepare(lists) }
            Task { await covers.readAll() }
            covers.follow(self.threads)
            Task { await water.read() }
            Task { await projectPictures.readAll() }
            Task { await topics.read() }
            #if targetEnvironment(macCatalyst)
                Task { await words.read() }
            #endif
        } catch is CancellationError {
        } catch {
            guard session === self.session, !Task.isCancelled else { return }
            failure = error.localizedDescription
        }
    }

    // MARK: - The Decisions plugin

    private var isDecisionsDue: Bool { ContinuousClock.now >= nextDecisions }
    private var isInboxDue: Bool { ContinuousClock.now >= nextInbox }

    /// Reads only what waits, as when a page shows a new card.
    func refreshInbox() async {
        guard let session, isInboxDue else { return }
        await session.prepare()
        guard session.state == .ready else { return }
        let asked = ContinuousClock.now
        async let queue = asked >= nextQueue ? Self.queue(session) : nil
        let (answer, queued) = await (Self.inbox(session), queue)
        guard session === self.session, !Task.isCancelled else { return }
        receive(answer)
        receive(queued, asOf: asked)
        await refreshCards()
    }

    /// What the thread's agent put before the person.
    func card(of threadID: String) -> DecisionInbox.Card? {
        let card = (inbox?.card(of: threadID) ?? otherCards[threadID])?
            .after(cardCalls.underWay[threadID] ?? [], ticks: desk.ticks)
        guard let attention = desk.attention else { return card }
        return card?.telling(attention.entries + attention.elsewhere + (attention.later ?? []).map(\.entry))
    }

    /// Keeps a thread's card while a view shows it, even one the inbox leaves out.
    func watchCard(of thread: ThreadReference) async {
        cardsOnShow.append(thread)
        await refreshCards()
        while !Task.isCancelled { try? await Task.sleep(for: .seconds(3600)) }
        cardsOnShow.firstIndex(of: thread).map { _ = cardsOnShow.remove(at: $0) }
    }

    private func refreshCards() async {
        guard let session, inbox != nil else { return }
        for thread in Set(cardsOnShow) where isLeftOut(thread) {
            let call = Request(
                method: "GET", path: "threads/\(thread.threadID)/plugin-metadata",
                query: [URLQueryItem(name: "pluginId", value: "decisions")])
            // A server out of reach for a moment still has the card.
            guard let notes = try? await Self.send(call, session) else { continue }
            guard session === self.session else { return }
            let title = self.thread(thread.threadID)?.title ?? ""
            let card = try? DecisionInbox.Card(notes: notes, of: thread, title: title)
            if card != otherCards[thread.threadID] { otherCards[thread.threadID] = card }
        }
        let known = Set(cardsOnShow.filter(isLeftOut).map(\.threadID))
        if !known.isSuperset(of: otherCards.keys) {
            otherCards = otherCards.filter { known.contains($0.key) }
        }
    }

    private func isLeftOut(_ thread: ThreadReference) -> Bool {
        thread.profileID == session?.profile.id && inbox?.card(of: thread.threadID) == nil
    }

    private func receive(_ answer: Result<DecisionInbox, any Error>) {
        switch answer {
        case .success(let inbox):
            if inbox != self.inbox { self.inbox = inbox }
        case .failure(let error):
            // A server out of reach for a moment still has what waited.
            guard (error as? RequestFailure)?.isMissing == true || error is DecodingError else { return }
            inbox = nil
            nextInbox = .now + Self.decisionsPause
        }
    }

    /// A server without the queue has the same in several lists.
    private func receive(
        _ answer: Result<Attention, any Error>?, asOf time: ContinuousClock.Instant
    ) {
        switch answer {
        case .success(let attention):
            hasQueue = true
            desk.receive(attention, asOf: time)
            let waiting = attention.entries + (attention.later ?? []).map(\.entry)
            designs.forget(allBut: Set(waiting.map(\.id) + [desk.undoable?.entryID].compactMap(\.self)))
            return
        case .failure(let error):
            // One out of reach for a moment still has what waited.
            guard (error as? RequestFailure)?.isMissing == true || error is DecodingError else { return }
            hasQueue = false
            nextQueue = .now + Self.decisionsPause
        case nil: break
        }
        desk.receive(
            Attention(inbox: inbox, decisions: decisions, threads: threads), asOf: time)
    }

    private static func queue(_ session: ServerSession) async -> Result<Attention, any Error> {
        do {
            return .success(
                try PluginAnswer.result(Attention.self, try await send(rpc("listQueue"), session)))
        } catch {
            return .failure(error)
        }
    }

    /// Gives an answer that can be taken back for a few seconds, with what was drawn for it.
    @discardableResult
    func answer(
        _ given: AttentionAnswer, to entry: Attention.Entry, saying text: String
    ) async -> Bool {
        if case .card(let itemID) = entry.source { RecordingPlayer.shared.leave(entry.threadID, itemID: itemID) }
        let answer: AttentionAnswer
        do {
            answer = try await designs.completing(given, to: entry, for: self)
        } catch {
            actionFailure = "What you drew couldn’t be sent: \(error.localizedDescription)"
            return false
        }
        if hasQueue { return await desk.answer(answer, saying: text) }
        guard let request = Self.request(for: answer, to: entry, in: inbox) else { return false }
        return await desk.answer(answer, saying: text, without: request)
    }

    /// Every coordinator's 14 days, the ones that want something first.
    var paces: [Pace] {
        guard let decisions else { return [] }
        let lines = decisions.coordinators.values
            .sorted { ($0.difficulty ?? -1, $0.id) > ($1.difficulty ?? -1, $1.id) }
            .map { (id: $0.id, hours: $0.resolutionHours) }
        return (desk.attention ?? Attention()).paces(
            lines, working: Attention.working(threads, among: Set(decisions.coordinators.keys)))
    }

    /// Its 14 days; nil if it's no coordinator.
    func pace(of threadID: String) -> Pace? {
        guard let coordinator = decisions?.coordinators[threadID] else { return nil }
        return (desk.attention ?? Attention()).paces(
            [(id: threadID, hours: coordinator.resolutionHours)],
            working: Attention.working(threads, among: [threadID])
        ).first
    }

    private static func inbox(_ session: ServerSession) async -> Result<DecisionInbox, any Error> {
        do {
            // The null asks for every project.
            let input = ["projectId": String?.none]
            let data = try await send(
                Request(
                    method: "POST", path: "\(DecisionsAnswer.plugin)/listDecisions",
                    body: try JSONEncoder().encode(input)), session)
            return .success(try DecisionsAnswer.inbox(data))
        } catch {
            return .failure(error)
        }
    }

    /// Why the last thing the person did about a thread's card wasn't done.
    func cardFailure(of threadID: String) -> String? {
        if let failure = cardCalls.failures[threadID] { return failure }
        guard let failure = desk.failure, let attention = desk.attention else { return nil }
        let isOnCard = (attention.entries + attention.elsewhere)
            .contains { $0.id == failure.entryID && $0.threadID == threadID && $0.isOnCard }
        return isOnCard ? failure.reason : nil
    }

    /// Whether the server did it. If not, `cardFailure` has the reason.
    @discardableResult
    func decide(_ call: DecisionCall) async -> Bool {
        RecordingPlayer.shared.leave(call.threadID, itemID: call.part)
        guard let session else { return false }
        return await cardCalls.add(call) { [weak self] in await self?.carryOut(call, session) }
    }

    /// Answers why it wasn't done.
    private func carryOut(_ call: DecisionCall, _ session: ServerSession) async -> String? {
        var refusal: String?
        do {
            refusal = DecisionsAnswer.refusal(try await Self.send(call.request, session))
        } catch {
            refusal = error.localizedDescription
        }
        guard session === self.session else { return refusal }
        // Its coordinator counts the questions left, and a snoozed one moves.
        if viewers > 0 {
            await reload(plugin: true)
            await refreshCards()
        } else {
            nextDecisions = .now
            await refreshInbox()
        }
        return refusal
    }

    /// What an agent said last, in full. The thread stays unread. Nil if that
    /// can't be had, or it said nothing.
    func latestAnswer(in threadID: String) async -> MessageText? {
        struct Answer: Decodable { let output: String? }
        let call = Request(method: "GET", path: "threads/\(threadID)/output")
        guard let session, let data = try? await Self.send(call, session) else { return nil }
        return await Task.detached {
            let output = try? JSONDecoder().decode(Answer.self, from: data).output
            return output.flatMap { $0.isEmpty ? nil : MessageText($0) }
        }.value
    }

    /// Names the projects of the settled threads. Those of before stay where
    /// they couldn't be read.
    private func complete(_ state: PluginState, _ projects: [ProjectSummary]) -> Decisions {
        var decisions = state.decisions
        let names = Dictionary(projects.map { ($0.id, $0.name) }) { first, _ in first }
        decisions.settled =
            state.settled?.map {
                $0.summary(projectName: names[$0.projectId] ?? "Another project", at: .now)
            } ?? self.decisions?.settled ?? []
        decisions.projects = state.projects ?? self.decisions?.projects ?? [:]
        return decisions
    }

    private func receive(_ answer: Result<Decisions, any Error>) {
        switch answer {
        case .success(let decisions):
            if decisions != self.decisions { self.decisions = decisions }
            knowsCoordinators = true
            losses = 0
            nextDecisions = .now + Self.decisionsInterval
        case .failure(let error):
            let isMissing = (error as? RequestFailure)?.isMissing == true
            // A server out of reach for a moment still has its coordinators.
            if isMissing {
                decisions = nil
                knowsCoordinators = true
            }
            let isFinal = isMissing || error is DecodingError
            losses = isFinal || knowsCoordinators ? 0 : losses + 1
            let pause = losses > 0
                ? min(.seconds(pow(2, Double(losses))), Self.decisionsInterval)
                : isFinal ? Self.decisionsPause : Self.decisionsInterval
            nextDecisions = .now + pause
        }
    }

    /// The plugin's own answers, and the threads bb archived lately.
    private struct PluginState: Sendable {
        var decisions = Decisions()
        /// Nil when they couldn't be read.
        var settled: [SidebarBootstrap.Thread]?
        /// The same.
        var projects: [String: ProjectState]?
    }

    private static func decisions(_ session: ServerSession) async -> Result<PluginState, any Error> {
        do {
            async let coordinators = send(rpc("listCoordinators"), session)
            async let lifecycle = send(rpc("listLifecycle"), session)
            // An older version of the plugin may not have these.
            async let automation = try? send(rpc("listAutomationThreads"), session)
            async let settings = try? send(
                Request(method: "GET", path: DecisionsAnswer.settings), session)
            async let settled = try? settled(session)
            async let projects = try? send(rpc("listProjectStates"), session)
            var state = PluginState()
            state.decisions.coordinators = try DecisionsAnswer.coordinators(try await coordinators)
            try DecisionsAnswer.readLifecycle(try await lifecycle, into: &state.decisions)
            if let ids = try? await automation.map(DecisionsAnswer.threadIDs) {
                state.decisions.automation = Set(ids)
            }
            if let isGrouping = try? await settings.map(DecisionsAnswer.groupsByProject) {
                state.decisions.groupsByProject = isGrouping
            }
            state.settled = await settled
            state.projects = await projects.flatMap { try? DecisionsAnswer.projects($0) }
            return .success(state)
        } catch {
            return .failure(error)
        }
    }

    /// How long a settled thread stays in the list. bb keeps it for good.
    private static let settledTime: TimeInterval = 24 * 60 * 60

    private static func settled(_ session: ServerSession) async throws -> [SidebarBootstrap.Thread] {
        let size = 100
        let oldest = Date.now - settledTime
        var threads: [SidebarBootstrap.Thread] = []
        for page in 0..<5 {
            let data = try await send(
                Request(
                    method: "GET", path: "threads",
                    query: [
                        URLQueryItem(name: "archived", value: "true"),
                        URLQueryItem(name: "limit", value: String(size)),
                        URLQueryItem(name: "offset", value: String(page * size)),
                    ]), session)
            let answer = try JSONDecoder().decode([SidebarBootstrap.Thread].self, from: data)
            // The latest come first.
            let recent = answer.filter { $0.archivedAt.map { Date(milliseconds: $0) > oldest } ?? false }
            threads += recent
            if recent.count < size { break }
        }
        return threads
    }

    private static func pullRequests(
        of threads: [ThreadSummary], _ session: ServerSession
    ) async -> [String: PullRequest]? {
        let environments = Set(threads.flatMap(\.environmentIDs)).sorted()
        var all: [String: PullRequest] = [:]
        // No more at once than bb's plugin takes.
        for start in stride(from: 0, to: environments.count, by: 200) {
            let keys = Array(environments[start..<min(start + 200, environments.count)])
            let call = Request(
                method: "POST", path: "plugins/bb--github-pr-status/rpc/pullRequests",
                body: try? JSONEncoder().encode(["keys": keys]))
            guard let data = try? await send(call, session),
                let pulls = try? PullRequest.byEnvironment(data)
            else { return nil }
            all.merge(pulls) { first, _ in first }
        }
        return all
    }

    // MARK: - Families

    private static func openFamilies(
        among threads: [ThreadSummary], _ session: ServerSession
    ) async -> Set<String>? {
        let families = Set(threads.compactMap(\.familyID))
        guard !families.isEmpty else { return [] }
        let call = Request(
            method: "POST", path: "\(DecisionsAnswer.plugin)/listCollapsedThreads",
            body: try? JSONEncoder().encode(["familyIds": families.sorted()]))
        guard let data = try? await send(call, session),
            let folded = try? DecisionsAnswer.threadIDs(data)
        else { return nil }
        return families.subtracting(folded)
    }

    func setFamily(_ id: String, isOpen: Bool) {
        guard let session else { return }
        if isOpen { openFamilies.insert(id) } else { openFamilies.remove(id) }
        foldsUnderWay += 1
        struct Input: Encodable {
            let threadId: String
            let collapsed: Bool
        }
        let call = Request(
            method: "POST", path: "\(DecisionsAnswer.plugin)/setThreadCollapsed",
            body: try? JSONEncoder().encode(Input(threadId: id, collapsed: !isOpen)))
        Task {
            // Nothing depends on it but how the list looks elsewhere.
            _ = try? await Self.send(call, session)
            foldsUnderWay -= 1
            foldsMade += 1
        }
    }

    // MARK: - Changing threads

    /// What was just done to a thread and how to take it back, for a short while.
    struct Undoable: Equatable, Sendable {
        let message: String
        let requests: [Request]
        /// Whether each has to wait for the one before.
        var isInOrder = true
    }

    private(set) var undoable: Undoable?
    var actionFailure: String?
    /// What was to go to several threads, by those that didn't get it.
    @ObservationIgnored var unsentReplies: [String: String] = [:]
    @ObservationIgnored private var undoExpiry: Task<Void, Never>?
    #if DEBUG
        /// Tests don't wait as long.
        @ObservationIgnored var undoTime: Duration = .seconds(10)
    #else
        private let undoTime: Duration = .seconds(10)
    #endif

    /// Whether the server did it. The list shows the result either way.
    @discardableResult
    func perform(_ action: Action, on thread: ThreadSummary) async -> Bool {
        await perform(on: [thread]) { _ in action }
    }

    /// The same for several, each with what suits it. The list shows at once
    /// what's sure to come of it.
    @discardableResult
    func perform(
        on threads: [ThreadSummary], _ action: (ThreadSummary) -> Action
    ) async -> Bool {
        await attempt(on: threads, action)?.isEmpty == true
    }

    /// Answers for which of them the server didn't do it; nil if there's none to do it, or
    /// another one by now.
    func attempt(
        on threads: [ThreadSummary], _ action: (ThreadSummary) -> Action
    ) async -> Set<String>? {
        guard let session, !threads.isEmpty else { return nil }
        let changes = threads.map { Change(thread: $0, action: action($0)) }
        changes.forEach(foresee)
        let answers = await Self.send(
            changes.map { Self.request($0.action, threadID: $0.thread.id) }, session)
        guard session === self.session else { return nil }
        var done: [(change: Change, answer: Data)] = []
        var failures: [String] = []
        for (change, answer) in zip(changes, answers) {
            switch answer {
            case .success(let data):
                if let reason = DecisionsAnswer.refusal(data) {
                    failures.append(reason)
                } else {
                    apply(change.action, answer: data)
                    done.append((change, data))
                }
            case .failure(let error):
                if !(error is CancellationError) { failures.append(error.localizedDescription) }
            }
        }
        if let undoable = undoable(done) { offerUndo(undoable) }
        if let reason = failures.first {
            actionFailure =
                threads.count == 1
                ? reason : "\(failures.count) of \(threads.count) didn't change. \(reason)"
        }
        let hasNewOwner = done.contains {
            if case .setCoordinator = $0.change.action { true } else { false }
        }
        if hasNewOwner { water.readSoon() }
        await reload(plugin: decisions != nil && done.contains { $0.change.action.movesThread })
        guard session === self.session else { return nil }
        return Set(threads.map(\.id)).subtracting(done.map(\.change.thread.id))
    }

    /// Their answers in the same order.
    private static func send(
        _ requests: [Request], _ session: ServerSession
    ) async -> [Result<Data, any Error>] {
        await withTaskGroup(of: (Int, Result<Data, any Error>).self) { group in
            var answers = [Result<Data, any Error>](
                repeating: .failure(CancellationError()), count: requests.count)
            var next = 0
            func add() {
                guard next < requests.count else { return }
                let (index, request) = (next, requests[next])
                next += 1
                group.addTask {
                    do { return (index, .success(try await send(request, session))) } catch {
                        return (index, .failure(error))
                    }
                }
            }
            // As many as a browser would send at once.
            for _ in 0..<6 { add() }
            for await (index, answer) in group {
                answers[index] = answer
                add()
            }
            return answers
        }
    }

    /// Shows a change before the server has made it. If it doesn't, the list is
    /// read again anyway.
    private func foresee(_ change: Change) {
        let edit: (inout ThreadSummary) -> Void
        switch change.action {
        case .markRead:
            edit = {
                $0.isUnread = false
                if $0.state == .unread || $0.state == .failed { $0.state = .idle }
            }
        case .markUnread:
            edit = {
                $0.isUnread = true
                if $0.state == .idle { $0.state = .unread }
            }
        case .pin:
            // The last one pinned comes first.
            edit = {
                if !$0.isPinned { $0.pinOrder = "" }
                $0.isPinned = true
            }
        case .unpin:
            edit = {
                $0.isPinned = false
                $0.pinOrder = nil
            }
        default: return
        }
        for project in projects.indices {
            for index in projects[project].threads.indices
            where projects[project].threads[index].id == change.thread.id {
                edit(&projects[project].threads[index])
            }
        }
    }

    // MARK: - The order of the pinned ones

    /// Gives a thread its place among the pinned ones it's shown with, and pins it if it isn't.
    /// It's there at once, and goes back if the server refuses.
    func pin(_ id: String, in shown: [String]) {
        guard let session, let thread = threads.first(where: { $0.id == id }) else { return }
        let pinned = threads.filter { $0.isPinned && $0.archivedAt == nil }
            .sorted { ($0.pinOrder ?? "~", $0.id) < ($1.pinOrder ?? "~", $1.id) }.map(\.id)
        let order = PinOrder(of: id, in: shown, among: pinned)
        guard order.all != pinned else { return }
        let before = projects.pins
        projects = projects.with(
            Dictionary(
                uniqueKeysWithValues: order.all.enumerated().map {
                    ($1, ThreadSummary.Pin(isPinned: true, order: String(format: "%06d", $0)))
                }))
        let earlier = pinning
        pinsUnderWay += 1
        pinning = Task {
            // Each names its neighbours, so they have to be there.
            await earlier?.value
            var requests = [Self.request(.place(after: order.after, before: order.before), threadID: id)]
            if !thread.isPinned { requests.insert(Self.request(.pin, threadID: id), at: 0) }
            do {
                for request in requests { _ = try await Self.send(request, session) }
            } catch {
                if session === self.session {
                    projects = projects.with(before)
                    actionFailure = error.localizedDescription
                }
            }
            pinsUnderWay -= 1
            pinsMade += 1
            if session === self.session, pinsUnderWay == 0 { await reload() }
        }
    }

    /// Moves threads as soon as the server did, without waiting to read it all.
    private func apply(_ action: Action, answer: Data) {
        switch action {
        case .snooze, .quickSnooze, .wake:
            if let snoozes = try? DecisionsAnswer.snoozes(answer) { decisions?.snoozes = snoozes }
        case .archive:
            let ids = Set(Self.archivedIDs(answer) ?? [])
            for thread in threads where ids.contains(thread.id) {
                var settled = thread
                settled.archivedAt = .now
                decisions?.settled.append(settled)
            }
            projects = projects.map { project in
                var project = project
                project.threads.removeAll { ids.contains($0.id) }
                return project
            }
        default: break
        }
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

    func undo() async {
        guard let session, let undoable else { return }
        clearUndo()
        do {
            if undoable.isInOrder {
                for request in undoable.requests { _ = try await Self.send(request, session) }
            } else {
                for answer in await Self.send(undoable.requests, session) { _ = try answer.get() }
            }
        } catch {
            actionFailure = error.localizedDescription
        }
        await reload(plugin: decisions != nil)
    }

    private func offerUndo(_ undoable: Undoable) {
        undoExpiry?.cancel()
        self.undoable = undoable
        undoExpiry = Task { [weak self, undoTime] in
            try? await Task.sleep(for: undoTime)
            if !Task.isCancelled { self?.undoable = nil }
        }
    }

    private func clearUndo() {
        undoExpiry?.cancel()
        undoable = nil
    }

    /// Something became of a thread the person is at, which its conversation hears of first.
    func learn(_ id: String, readAt time: Double?) async {
        if let date = time.map(Date.init(milliseconds:)),
            let known = threads.first(where: { $0.id == id }), date > known.readAt ?? .distantPast
        {
            reads[id] = (date, .now)
            projects.read(id, at: date)
        }
        await reload()
    }

    /// Reads the list again after a change, and with `plugin` what the plugin
    /// makes of it. A read that began earlier may not know of the change.
    private func reload(plugin: Bool = false) async {
        while let earlier = loading {
            await earlier.value
            if loading == earlier { loading = nil }
        }
        if plugin { nextDecisions = .now }
        await refresh()
    }
}
