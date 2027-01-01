import Foundation
import Observation

/// One thread's conversation as the app shows it, kept up to date.
@MainActor
@Observable
final class Conversation {
    enum Phase: Equatable {
        case loading, ready
        /// The app can't make anything of it, but the page may.
        case failed(String)
        /// The server has no such thread.
        case gone
    }

    /// An entry that keeps its place while what it shows changes, so that one
    /// being written doesn't have the others drawn again.
    @MainActor
    @Observable
    final class Entry: Identifiable {
        nonisolated let id: String
        fileprivate(set) var row: TimelineRow
        /// The pages it leads to without a card, as the one before shows them.
        fileprivate(set) var repeatedPages: Set<URL> = []

        fileprivate init(_ row: TimelineRow) {
            id = row.id
            self.row = row
        }
    }

    private struct Said {
        let version: String
        let content: CallContent
    }

    private struct Gist: Equatable {
        let showpieces: [Showpiece]
        let traces: ServerTraces
        var isEmpty: Bool { showpieces.isEmpty && traces.isEmpty }

        init(_ row: TimelineRow) {
            showpieces = Showpiece.all(in: row)
            traces = ServerTraces(row)
        }
    }

    let threadID: String
    let projectID: String?
    let pending: Pending
    /// Whether its messages are laid out while the person is elsewhere. What asks other servers
    /// or runs an agent's code waits as well.
    var waits = false
    private(set) var phase: Phase = .loading
    private(set) var entries: [Entry] = []
    /// Counts how often they changed, in number or in what they show.
    @ObservationIgnored private(set) var revision = 0
    /// The pages, surfaces and pictures in the messages that are here, the latest first.
    /// This and the next are kept, as the details and the header would else be made anew
    /// with each piece of an answer.
    private(set) var showpieces: [Showpiece] = []
    /// What the messages say of servers.
    private(set) var serverTraces = ServerTraces()
    /// Those of each row that has any.
    @ObservationIgnored private var gists: [Entry.ID: Gist] = [:]
    private(set) var working: TimelineEngine.Working?
    /// What the agent did, if nothing was said since.
    var lastRun: AgentRun? {
        if case .run(let run) = entries.last?.row { run } else { nil }
    }
    /// What the agent has going besides its answers.
    private(set) var work: [ActiveWork] = []
    private(set) var context: ContextUsage?
    /// What the person stopped in the background, until it's gone.
    private(set) var stopping: Set<String> = []
    private(set) var stopFailure: String?
    private(set) var hasOlder = false
    /// Whether the server can't be reached for longer than a moment.
    var isCutOff: Bool { isFeedLost || lostReads > Self.fewReads }
    private var isFeedLost = false
    /// How often in a row it couldn't be read.
    private var lostReads = 0
    private(set) var isLoadingOlder = false
    /// Counts the messages the person sent since the conversation opened, for
    /// the view to go to the end with each.
    private(set) var sentCount = 0
    /// What to look at first: where the person left off, or what a link leads to.
    private(set) var aim: Aim?
    /// How many there were. A view that stays from one visit to the next goes by it.
    @ObservationIgnored private var aims = 0
    /// What there is to say about the last thing the person wanted, for a moment.
    private(set) var remark: String?
    /// Whether the thread can go on from an earlier message, once or again.
    private(set) var canFork = false
    private(set) var canEdit = false
    /// What the thread's agent is called, for who can't see whose words are where.
    private(set) var agentName: String?
    /// The plugins the server runs, by id.
    private(set) var plugins: Set<String> = []
    /// The message the person just sent, until the server has it.
    private(set) var echo: Echo?
    /// The message that took its place, and when.
    @ObservationIgnored private var landed: (id: Entry.ID, time: ContinuousClock.Instant)?
    /// What a message box has to know of the thread; nil until it's read.
    private(set) var about: About?

    struct About: Equatable, Sendable {
        let projectID, providerID: String
        let environmentID: String?
        let isArchived: Bool
        /// Whether the place it worked at is gone.
        var hasLostPlace = false

        /// Whether nothing more can be said in it.
        var isClosed: Bool { isArchived || hasLostPlace }
    }

    struct Aim: Equatable {
        let id: Entry.ID
        let isMessage: Bool
        /// Tells one from the next that leads to the same.
        let turn: Int
        /// How far into it, as a share of its height.
        var depth = 0.0
    }

    struct Echo: Equatable, Identifiable {
        let id = UUID()
        let parts: [MessageDraft.Part]
        private let time: ContinuousClock.Instant

        init(parts: [MessageDraft.Part], time: ContinuousClock.Instant = .now) { (self.parts, self.time) = (parts, time) }

        /// Its row may be made anew later, and then it isn't.
        var isFresh: Bool { time.duration(to: .now) < .seconds(0.5) }
        /// On a usual day it's there sooner, and then nobody needs a word for it.
        static let patience = Duration.seconds(3)
        /// How long until it says that it's still on its way.
        func patience(at now: ContinuousClock.Instant = .now) -> Duration {
            max(.zero, Self.patience - time.duration(to: now))
        }
    }

    /// What's known of the pictures in it.
    let pictures = PictureFates()
    /// And of its recordings.
    let recordings = Recordings()
    @ObservationIgnored let session: ServerSession
    @ObservationIgnored private var fetches: [String: Task<Bool, Never>] = [:]
    /// Up to when the person has read the thread, as the list of threads has it.
    /// The page marks a thread read as soon as it opens, so that's asked first.
    @ObservationIgnored var readBefore: () -> Date? = { nil }
    /// What the thread has open in its right panel is another.
    @ObservationIgnored var onTabsChange: () -> Void = {}
    /// A plugin told all it's connected to something; nil if that may have been missed.
    @ObservationIgnored var onSignal: (String?) -> Void = { _ in }
    /// The same as the server last said, in an earlier visit.
    private(set) var lastReadAt: Double?
    /// The time to go by for the first answer of a visit; nil after that.
    @ObservationIgnored private var leftAt: Double?
    /// Whether the person just came, and is to be led to what's new.
    @ObservationIgnored private var isArriving = false
    /// How far the person has read, by the view they read it in. Nil at the end.
    @ObservationIgnored var whereabouts: () -> (id: Entry.ID, depth: Double)? = { nil }
    /// Until when a next view goes on where the last one was.
    @ObservationIgnored private var keptUntil: ContinuousClock.Instant?
    private var keepsPlace: Bool { keptUntil.map { $0 > .now } ?? false }
    @ObservationIgnored private var wanted: Int?
    @ObservationIgnored private let pause = LiveFeed.Pause()
    @ObservationIgnored private var isSeeking = false
    @ObservationIgnored private var engine: TimelineEngine?
    @ObservationIgnored private var drawing: Task<Void, Never>?
    @ObservationIgnored private var isStale = false
    @ObservationIgnored private var isOpening = false
    @ObservationIgnored private var nextTry: Task<Void, Never>?
    /// The time until the first of those, which doubles with each.
    @ObservationIgnored var patience = Duration.seconds(2)
    private static let mostPatience = Duration.seconds(60)
    private static let fewReads = 2
    /// How many views follow it. Going from one to the next, there are two for a moment.
    @ObservationIgnored private var followers = 0
    var isFollowed: Bool { followers > 0 }
    /// Nobody is there any more.
    @ObservationIgnored var onLeave: () -> Void = {}
    /// Whether it's as it should be for who comes next.
    @ObservationIgnored private(set) var isPrepared = false
    @ObservationIgnored private var preparing: Task<Bool, Never>?
    /// What the cards of calls said last, for those made again to say it at once.
    @ObservationIgnored private var contents: [AgentCall.ID: Said] = [:]
    @ObservationIgnored private var cards = RepeatedCards()
    @ObservationIgnored private var cardWishes: LinkPreviews.Wishes?
    /// Whether to hear of what becomes known of links.
    @ObservationIgnored private var hearsOfLinks = false
    /// Whether to look again if its place is still there.
    @ObservationIgnored private var doubtsPlace = true
    @ObservationIgnored private var knowsPlugins = false
    /// What the person opened that still has to load.
    @ObservationIgnored private var awaited: Set<String> = []
    @ObservationIgnored private var learning: Task<Void, Never>?
    /// Whether the server doesn't say who sent what.
    @ObservationIgnored private var hidesOrigins = false
    @ObservationIgnored private(set) var growth = ScrollKeeper.Growth.atEnd
    @ObservationIgnored private var lastSent: String?
    @ObservationIgnored private var providers: [String: Provider] = [:]

    init(threadID: String, projectID: String?, session: ServerSession) {
        self.threadID = threadID
        self.projectID = projectID
        self.session = session
        pending = Pending(threadID: threadID, session: session)
        pending.reload = { [weak self] in
            guard let self, let engine = self.engine else { return }
            await catchUp(engine)
        }
    }

    /// Follows the thread until the caller stops, however long the server is away.
    func follow() async {
        followers += 1
        defer {
            followers -= 1
            if followers == 0 { leave() }
        }
        do {
            if let preparing { _ = await preparing.value }
            let isPrepared = isPrepared
            self.isPrepared = false
            let engine = try await engineOrNew()
            if phase != .ready { phase = .loading }
            doubtsPlace = true
            let keepsPlace = keepsPlace
            keptUntil = nil
            if !keepsPlace {
                noteArrival()
                if isPrepared {
                    // It leads to what's new already.
                    isArriving = aim == nil
                } else {
                    if wanted == nil { aim = nil }
                    try await engine.visit()
                }
            }
            hidesOrigins = false
            // The page shows up sooner than the live connection stands.
            await catchUp(engine)
            for await event in LiveFeed.events(session, threadID: threadID, pause: pause) {
                try Task.checkCancellation()
                await take(event, engine)
            }
        } catch is CancellationError {
        } catch {
            if phase != .ready { phase = .failed(error.localizedDescription) }
        }
    }

    private func engineOrNew() async throws -> TimelineEngine {
        if let engine { return engine }
        let new = try await TimelineEngine.fresh()
        // Somebody else may have been sooner.
        if let engine { return engine }
        engine = new
        return new
    }

    private func noteArrival() {
        let left = max(readBefore().map { Double($0.milliseconds) } ?? 0, lastReadAt ?? 0)
        leftAt = left > 0 ? left : nil
        isArriving = true
    }

    private func leave() {
        nextTry?.cancel()
        // Where this visit led to is over.
        if wanted == nil, !keepsPlace { aim = nil }
        onLeave()
    }

    // MARK: - Ahead of the person

    /// Reads it as if the person came now, for it to be there when they do. It only reads: the
    /// server isn't told that anyone was here. Answers whether all went well.
    @discardableResult
    func prepare() async -> Bool {
        if let preparing { return await preparing.value }
        guard !isFollowed else { return false }
        isPrepared = false
        let task = Task {
            isPrepared = await isReadAhead()
            preparing = nil
            return isPrepared
        }
        preparing = task
        return await task.value
    }

    private func isReadAhead() async -> Bool {
        do {
            let engine = try await engineOrNew()
            noteArrival()
            if wanted == nil { aim = nil }
            try await engine.visit()
            hidesOrigins = false
            try await read(engine)
            await arrive()
            if doubtsPlace { await readPlace() }
            await readPlugins()
            return phase == .ready && !pending.isStale
        } catch {
            // Who comes reads it again, and says what's wrong.
            return false
        }
    }

    /// Reads what the cards say that show first, unless somebody came meanwhile.
    func prepareCards(in height: Double, most: Int) async {
        // How wide its column will be isn't known yet.
        let ruler = RowRuler(.init(ThreadColumn(), .large))
        let first = RowSight.first(of: entries, at: aim?.id, in: height) { ruler.height(of: $0.row) }
        let calls = entries[first].reversed().flatMap { entry -> [AgentCall] in
            guard case .run(let run) = entry.row else { return [] }
            return Array(run.isLive || run.endsWithLook ? run.calls.suffix(4) : run.calls.prefix(4))
        }
        for call in calls.filter(\.hasContent).prefix(most) where contents[call.id]?.version != call.version {
            guard !isFollowed else { return }
            _ = await content(of: call)
        }
    }

    private func take(_ event: LiveFeed.Event, _ engine: TimelineEngine) async {
        switch event {
        case .lost: isFeedLost = true
        case .connected:
            isFeedLost = false
            doubtsPlace = true
            hidesOrigins = false
            onTabsChange()
            onSignal(nil)
            await catchUp(engine)
        case .message(let json):
            if json.contains("\"tabs-changed\"") { onTabsChange() }
            if json.contains("\"plugin-signal\"") { onSignal(json) }
            if json.contains("\"environment-changed\"") { doubtsPlace = true }
            switch try? await engine.hear(json) {
            case .applied:
                // A message of the person's own is awaited, and shows at once.
                if echo == nil, json.contains("\"role\":\"user\"") {
                    await learnOrigins(engine)
                } else {
                    await render()
                }
            case .thread, .refetch: await catchUp(engine)
            case .ignored, nil: break
            }
        }
    }

    // MARK: - Reading

    private func get(_ path: String, _ query: [String: String] = [:]) async throws -> Data {
        let items = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        return try await ThreadBoard.send(
            .init(method: "GET", path: path, query: items), session)
    }

    private func text(_ path: String, _ query: [String: String]) async throws -> String {
        String(decoding: try await get(path, query), as: UTF8.self)
    }

    /// Reads what changed, and again a little later as long as that doesn't work: the
    /// next change may be long in coming.
    private func catchUp(_ engine: TimelineEngine) async {
        nextTry?.cancel()
        nextTry = nil
        guard await !hasRead(engine), !Task.isCancelled, nextTry == nil else { return }
        nextTry = Task { [weak self, patience] in
            var pause = patience
            while true {
                try? await Task.sleep(for: pause)
                guard !Task.isCancelled, let self, await !hasRead(engine) else { return }
                pause = min(pause * 2, Self.mostPatience)
            }
        }
    }

    /// Answers whether there's no more to be had for now.
    private func hasRead(_ engine: TimelineEngine) async -> Bool {
        do {
            try await read(engine)
        } catch {
            guard !Task.isCancelled else { return false }
            let outlook = Outlook(after: error, signsInItself: session.profile.mode == .connect)
            if outlook == .later {
                lostReads += 1
                return false
            }
            // What's here stays, whatever the server says of it now.
            if phase != .ready {
                phase = outlook == .never ? .gone : .failed(error.localizedDescription)
            }
            return true
        }
        if lostReads > 0 { lostReads = 0 }
        if doubtsPlace { Task { await readPlace() } }
        Task { await readPlugins() }
        await arrive()
        return !pending.isStale
    }

    /// What's to be expected of a thread that couldn't be read.
    enum Outlook: Equatable {
        /// It may come once the server can be reached again.
        case later
        case never
        /// Only the page may know what to do.
        case page

        init(after error: any Error, signsInItself: Bool) {
            switch error {
            case is CancellationError, is URLError: self = .later
            case let failure as ThreadBoard.RequestFailure:
                self =
                    switch failure.status {
                    case _ where failure.isMissing: .never
                    case 401, 403: signsInItself ? .later : .page
                    case 408, 425, 429, 500...: .later
                    default: .page
                    }
            default: self = .page
            }
        }
    }

    private func read(_ engine: TimelineEngine) async throws {
        async let state: Void = readThread(engine)
        // The cards have their place as soon as the messages show.
        async let cards: Void = session.links.prepare(session)
        try await readTimeline(engine)
        try await state
        await cards
        await learnOrigins(engine)
    }

    /// Learns which messages a plugin sent, and draws. For a moment that waits: what a plugin
    /// sent would look like the person's own, and then change.
    private func learnOrigins(_ engine: TimelineEngine) async {
        guard !hidesOrigins, (try? await engine.originsQuery()) != nil else { return await render() }
        if learning == nil {
            learning = Task {
                await readOrigins(engine)
                learning = nil
                await render()
            }
        }
        let end = ContinuousClock.now + .milliseconds(600)
        while learning != nil, .now < end, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(15)) }
        await render()
    }

    private func readOrigins(_ engine: TimelineEngine) async {
        for _ in 0..<Self.mostSteps {
            guard let query = try? await engine.originsQuery() else { return }
            do {
                try await engine.addOrigins(text("threads/\(threadID)/events", query))
            } catch {
                return hidesOrigins = true
            }
        }
    }

    private func readTimeline(_ engine: TimelineEngine) async throws {
        var query = ["deferContent": "true"]
        let path = "threads/\(threadID)/timeline"
        if let tag = try await engine.tag() {
            query["afterTag"] = tag
            guard try await engine.receive(text(path, query)) == .refetch else { return }
            query["afterTag"] = nil
        }
        _ = try await engine.receive(text(path, query))
    }

    private struct Thread: Decodable {
        struct Runtime: Decodable { let displayStatus: String }
        let id, projectId, providerId, status: String
        let runtime: Runtime
        let updatedAt, latestAttentionAt: Double
        let lastReadAt, statusChangedAt, archivedAt: Double?
        let environmentId: String?
        /// A server from before this leaves it out.
        let canEditMessages: Bool?
    }

    private func readThread(_ engine: TimelineEngine) async throws {
        async let lists = pending.fetch()
        let thread = try JSONDecoder().decode(
            Thread.self, from: try await get("threads/\(threadID)"))
        let hasNew = await pending.show(
            lists, status: thread.status, displayStatus: thread.runtime.displayStatus, with: engine)
        // What the person just wrote waits, and shows as that.
        if hasNew { echo = nil }
        let isSamePlace = about?.environmentID == thread.environmentId
        let about = About(
            projectID: thread.projectId, providerID: thread.providerId,
            environmentID: thread.environmentId, isArchived: thread.archivedAt != nil,
            hasLostPlace: isSamePlace && self.about?.hasLostPlace == true)
        if !isSamePlace { doubtsPlace = true }
        if about != self.about { self.about = about }
        let readAt = [leftAt, thread.lastReadAt].compactMap(\.self).min()
        leftAt = nil
        if lastReadAt != thread.lastReadAt { lastReadAt = thread.lastReadAt }
        let provider = await provider(thread.providerId)
        if agentName != provider?.displayName { agentName = provider?.displayName }
        canFork =
            provider?.capabilities?.supportsFork == true && thread.environmentId != nil
            && thread.archivedAt == nil
        canEdit = thread.canEditMessages == true && thread.archivedAt == nil
        try await engine.setThread(
            .init(
                id: thread.id, status: thread.status, displayStatus: thread.runtime.displayStatus,
                hasPendingInteraction: pending.asks?.isEmpty == false, updatedAt: thread.updatedAt,
                statusChangedAt: thread.statusChangedAt, lastReadAt: readAt, latestAttentionAt: thread.latestAttentionAt))
    }

    /// The server refuses to say more in a thread whose place it took down.
    private func readPlace() async {
        struct Place: Decodable {
            let status, hostLifecycle: String?
            var isGone: Bool { status == "destroyed" || (hostLifecycle ?? "active") != "active" }
        }
        doubtsPlace = false
        guard let id = about?.environmentID else { return }
        guard let data = try? await get("environments/\(id)"),
            let place = try? JSONDecoder().decode(Place.self, from: data)
        else {
            doubtsPlace = true
            return
        }
        guard about?.environmentID == id, about?.hasLostPlace != place.isGone else { return }
        about?.hasLostPlace = place.isGone
    }

    private struct Provider: Decodable {
        struct Capabilities: Decodable { let supportsFork: Bool? }
        let id: String
        let displayName: String?
        let capabilities: Capabilities?
    }

    private func provider(_ id: String) async -> Provider? {
        if providers.isEmpty, let data = try? await get("system/providers"),
            let known = try? JSONDecoder().decode([Provider].self, from: data)
        {
            providers = Dictionary(known.map { ($0.id, $0) }, uniquingKeysWith: { $1 })
        }
        return providers[id]
    }

    private func readPlugins() async {
        struct Summary: Decodable {
            struct Plugin: Decodable {
                let id, status: String
            }
            let plugins: [Plugin]
        }
        guard !knowsPlugins, let data = try? await get("plugins/shell-summary"),
            let summary = try? JSONDecoder().decode(Summary.self, from: data)
        else { return }
        knowsPlugins = true
        plugins = Set(summary.plugins.filter { $0.status == "running" }.map(\.id))
    }

    // MARK: - Showing

    /// Several changes at once are drawn once. For all who asked, it's over when theirs shows.
    private func render() async {
        isStale = true
        if let drawing { return await drawing.value }
        guard let engine else { return }
        let drawing = Task {
            while isStale {
                isStale = false
                guard let update = try? await engine.render() else { continue }
                show(update, isOpening: isOpening)
                isOpening = false
                for request in update.requests { load(request, engine) }
            }
            drawing = nil
        }
        self.drawing = drawing
        await drawing.value
    }

    func show(_ update: TimelineEngine.Update, isOpening: Bool = false) {
        defer { revision += 1 }
        var known = Dictionary(uniqueKeysWithValues: entries.map { ($0.id, $0) })
        for row in update.rows {
            if let entry = known[row.id] {
                entry.row = row
            } else {
                known[row.id] = Entry(row)
            }
        }
        if let order = update.order { entries = order.compactMap { known[$0] } }
        sortCards(after: update.rows, hasOrder: update.order != nil)
        sumUp(update)
        growth = isOpening ? .inside : .atEnd
        if working != update.working { working = update.working }
        if hasOlder != update.hasOlder { hasOlder = update.hasOlder }
        if let work = update.work {
            self.work = work
            stopping.formIntersection(work.flatMap(\.items).compactMap(\.stopId))
        }
        if let context = update.context, context.usage != self.context { self.context = context.usage }
        noticeSent()
        if isArriving, wanted == nil, let new = entries.first(where: \.isDivider) {
            isArriving = false
            look(at: new.id, isMessage: false)
        }
        isNewAbove = update.isNewAbove ?? false
        if phase != .ready { phase = .ready }
    }

    /// Works out what the details and the header say of the messages, and only looks at
    /// the rows that changed.
    private func sumUp(_ update: TimelineEngine.Update) {
        let before = gists
        for row in update.rows {
            let gist = Gist(row)
            gists[row.id] = gist.isEmpty ? nil : gist
        }
        if let order = update.order, !gists.isEmpty {
            let ids = Set(order)
            gists = gists.filter { ids.contains($0.key) }
        }
        // Another order alone may change that of the pieces.
        guard update.order != nil || gists != before else { return }
        let found = gists.isEmpty ? [] : entries.compactMap { gists[$0.id] }
        let pieces = found.reversed().flatMap(\.showpieces)
        if pieces != showpieces { showpieces = pieces }
        let traces = found.reduce(into: ServerTraces()) { $0.add($1.traces) }
        if traces != serverTraces { serverTraces = traces }
    }

    // MARK: - The same card again

    /// The entries in view, where no card may come or go.
    @ObservationIgnored var visible: () -> Set<Entry.ID> = { [] }
    /// Told of the entries that have other cards now.
    @ObservationIgnored var onCards: (Set<Entry.ID>) -> Void = { _ in }
    /// Those that keep theirs only as they're in view.
    var heldCards: Set<Entry.ID> { cards.held }

    private func sortCards(after rows: [TimelineRow], hasOrder: Bool) {
        hearOfLinks()
        let isNew = cardWishes != session.links.wishes
        cardWishes = session.links.wishes
        let isChanged = cards.take(isNew ? entries.map(\.row) : rows) {
            session.links.cards(for: $0, on: session.profile.serverURL)
        }
        if isChanged || hasOrder { sortCards() }
    }

    /// Has each page show once among cards that follow each other.
    func sortCards() {
        let answers = session.links.answers
        let known = Dictionary(uniqueKeysWithValues: entries.map { ($0.id, $0) })
        let sorted = cards.sort(
            entries.map(\.id), isPlain: { answers[$0] == LinkPreviews.Answer.none },
            repeated: { known[$0]?.repeatedPages ?? [] }, visible: visible)
        var changed: Set<Entry.ID> = []
        for entry in entries where entry.repeatedPages != sorted[entry.id] ?? [] {
            entry.repeatedPages = sorted[entry.id] ?? []
            changed.insert(entry.id)
        }
        if !changed.isEmpty { onCards(changed) }
    }

    /// A call's own card shows a page as large as a link's does.
    func note(_ page: URL, of call: AgentCall) {
        if cards.take(page, of: call.id) { sortCards() }
    }

    private func hearOfLinks() {
        guard !hearsOfLinks else { return }
        hearsOfLinks = true
        let links = session.links
        withObservationTracking {
            _ = (links.answers, links.wishes)
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.hearsOfLinks = false
                self.sortCards(after: [], hasOrder: true)
            }
        }
    }

    private func noticeSent() {
        let last = entries.last { if case .message = $0.row { true } else { false } }?.id
        if phase == .ready, let last, last != lastSent, entries.last?.id == last {
            if echo != nil { landed = (last, .now) }
            noticeOwn()
        }
        lastSent = last
    }

    /// Whether it only just took the place of its echo. A row made anew later has nothing to show of that.
    func hasJustLanded(_ id: Entry.ID) -> Bool {
        landed.map { $0.id == id && $0.time.duration(to: .now) < .seconds(0.5) } ?? false
    }

    /// Something the person wrote is here.
    private func noticeOwn() {
        echo = nil
        sentCount += 1
    }

    private func load(_ request: TimelineEngine.Request, _ engine: TimelineEngine) {
        Task {
            if let delay = request.delayMs { try? await Task.sleep(for: .milliseconds(delay)) }
            await fetch(request, engine)
            if awaited.remove(request.rowId) != nil { isOpening = true }
            await render()
        }
    }

    @discardableResult
    private func fetch(_ request: TimelineEngine.Request, _ engine: TimelineEngine) async -> Bool {
        do {
            let path = "threads/\(threadID)/timeline/turn-summary-details"
            try await engine.addDetail(request.rowId, text(path, request.query))
            return true
        } catch {
            try? await engine.failDetail(request.rowId)
            return false
        }
    }

    /// What a call is about. Only the end of a long output, unless it's to be the
    /// whole.
    func content(of call: AgentCall, isWhole: Bool = false) async -> CallContent? {
        let content = await read(call, isWhole: isWhole)
        if let content, !isWhole, content.body != nil {
            contents[call.id] = Said(version: call.version, content: content)
        }
        return content
    }

    /// The same as far as it was read before, which may be a bit old.
    func known(of call: AgentCall) -> CallContent? { contents[call.id]?.content }

    private func read(_ call: AgentCall, isWhole: Bool) async -> CallContent? {
        guard let engine, let content = try? await engine.call(call.id, isWhole: isWhole) else {
            return nil
        }
        for request in content.requests {
            fetches[request.rowId] = Task {
                defer { fetches[request.rowId] = nil }
                return await fetch(request, engine)
            }
        }
        // Another view may have asked for the same already.
        let awaited = Set(content.requests.map(\.rowId)).union([call.id]).compactMap { fetches[$0] }
        var hasMore = false
        for fetch in awaited where await fetch.value { hasMore = true }
        return hasMore ? try? await engine.call(call.id, isWhole: isWhole) : content
    }

    // MARK: - What the person does

    /// Something in an entry folds or unfolds by the view's own doing.
    func willUnfold() { growth = .inside }

    func setOpen(_ rowID: String, _ isOpen: Bool) {
        isOpening = true
        if isOpen { awaited.insert(rowID) } else { awaited.remove(rowID) }
        act { try await $0.setOpen(rowID, isOpen) }
    }

    /// Loads an entry's content again, or more of it.
    func loadDetail(_ rowID: String) {
        isOpening = true
        awaited.insert(rowID)
        act { try await $0.loadDetail(rowID) }
    }

    /// Doesn't wait for the next attempt to reach the server.
    func reconnect() {
        pause.end()
        if lostReads > 0, let engine { Task { await catchUp(engine) } }
    }

    /// Lets go of older entries, once the person is back at the end.
    func release() {
        act { try await $0.release() }
    }

    func edit(_ message: QueuedMessage, _ text: String) async {
        guard let engine else { return }
        await pending.edit(message, text, with: engine)
    }

    func pageTokens() async -> String { (try? await engine?.pageTokens()) ?? "[]" }

    func pageDocument(_ html: String, base: String, _ look: String) async -> String? {
        try? await engine?.pageDocument(html, base: base, look: look)
    }

    func pageTheme(_ look: String) async -> String? { try? await engine?.pageTheme(look) }

    /// Ends something that runs in the background.
    func stopBackground(_ id: String) async {
        stopping.insert(id)
        stopFailure = nil
        do {
            _ = try await ThreadBoard.send(
                .init(method: "POST", path: "threads/\(threadID)/background-tasks/\(id)/stop"),
                session)
        } catch {
            stopping.remove(id)
            stopFailure = error.localizedDescription
        }
    }

    /// Sends a message again that says something else. The agent forgets what
    /// came after it.
    func edit(_ message: UserMessage, _ text: String) async throws {
        guard let engine, let body = try await engine.editSent(message.id, to: text) else { return }
        _ = try await ThreadBoard.send(
            .init(
                method: "POST", path: "threads/\(threadID)/edit-message", body: Data(body.utf8)),
            session)
        try? await read(engine)
    }

    private func act(_ change: @escaping @Sendable (TimelineEngine) async throws -> Void) {
        guard let engine else { return }
        Task {
            try? await change(engine)
            await render()
        }
    }

    // MARK: - Getting to a place

    /// How often to ask for more at most, to get to one.
    private static let mostSteps = 20
    /// How long a message just sent shows without the server.
    private static let echoTime = Duration.seconds(20)
    @ObservationIgnored private var isNewAbove = false

    /// Shows what the person sends before the server has it.
    func echo(_ parts: [MessageDraft.Part]) -> Echo {
        let echo = Echo(parts: parts)
        self.echo = echo
        Task {
            try? await Task.sleep(for: Self.echoTime)
            takeBack(echo)
        }
        return echo
    }

    /// It couldn't be sent, or waits for its turn.
    func takeBack(_ echo: Echo?) { if self.echo == echo { self.echo = nil } }

    /// Goes to a message by its number, once the thread is here.
    func find(_ message: Int) {
        remark = nil
        wanted = message
        if phase == .ready { Task { await seek() } }
    }

    func say(_ remark: String?) { self.remark = remark }

    /// Starts another thread from an answer. Answers what it's called on the
    /// server, or nil if that wasn't possible.
    func fork(from answer: Answer) async -> (id: String, projectID: String)? {
        struct Origin: Encodable {
            let sourceThreadId: String
            let sourceSeqEnd: Int
            let origin = "app"
        }
        struct Fork: Decodable { let id, projectId: String }
        do {
            let origin = Origin(sourceThreadId: threadID, sourceSeqEnd: answer.seqEnd)
            let data = try await ThreadBoard.send(
                .init(method: "POST", path: "threads/fork", body: try JSONEncoder().encode(origin)),
                session)
            let fork = try JSONDecoder().decode(Fork.self, from: data)
            return (fork.id, fork.projectId)
        } catch {
            remark = error.localizedDescription
            return nil
        }
    }

    /// The window is about to show it in another view, as an iPhone Duo does once it's opened or
    /// closed. The person stays where they are. If no other view comes soon, who comes later is led
    /// to what's new as ever.
    func keepPlace(for time: Duration = .seconds(5)) {
        guard isFollowed, wanted == nil, let (id, depth) = whereabouts() else { return }
        aims += 1
        aim = Aim(id: id, isMessage: false, turn: aims, depth: depth)
        keptUntil = .now + time
    }

    /// Has the view go to an entry that's here.
    func look(at id: Entry.ID, isMessage: Bool) {
        aims += 1
        aim = Aim(id: id, isMessage: isMessage, turn: aims)
    }

    /// Leads to what the person came for: a message, or what's new.
    private func arrive() async {
        if wanted != nil { return await seek() }
        for _ in 0..<Self.mostSteps where isArriving && isNewAbove {
            guard await loadOlder() else { break }
        }
        isArriving = false
    }

    private func seek() async {
        guard let engine, !isSeeking else { return }
        isSeeking = true
        defer { isSeeking = false }
        isArriving = false
        for _ in 0..<Self.mostSteps {
            guard let message = wanted, let place = try? await engine.reveal(message) else { break }
            if let id = place.rowId {
                wanted = nil
                await render()
                look(at: id, isMessage: true)
                return
            }
            guard place.isOlder, await loadOlder() else { break }
        }
        wanted = nil
        remark = "That message is gone."
    }

    /// Answers whether there was more.
    @discardableResult
    func loadOlder() async -> Bool {
        guard hasOlder, !isLoadingOlder, let engine, let query = try? await engine.olderQuery(),
            let values = try? JSONDecoder().decode([String: String].self, from: Data(query.utf8))
        else { return false }
        isLoadingOlder = true
        defer { isLoadingOlder = false }
        do {
            try await engine.prepend(text("threads/\(threadID)/timeline", values), for: query)
        } catch let failure as ThreadBoard.RequestFailure where failure.status == 400 {
            // The place it asked from is gone, as after the thread was compacted.
            try? await engine.recover()
        } catch {
            return false
        }
        if let engine = self.engine { await learnOrigins(engine) }
        return true
    }
}

extension Conversation.Entry {
    var isDivider: Bool { if case .divider = row { true } else { false } }
}
