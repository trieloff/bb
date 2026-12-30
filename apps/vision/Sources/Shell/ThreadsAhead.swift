import Observation
import SwiftUI

/// Reads the threads in sight before the person goes to one, so that it's there at once: what
/// the pointer is on, what's pinned, what back and forward lead to, and the rest from the top.
///
/// What was read stays right by the board's news. Nothing here asks by the clock, holds a
/// connection, or tells the server that the person was anywhere.
@MainActor
final class ThreadsAhead {
    /// Where threads can be in sight.
    enum Place: Hashable, Sendable {
        case list(AppTab)
        /// Beside the thread on show.
        case side
    }

    /// What there is to go by when choosing.
    struct Sight: Equatable, Sendable {
        var pointed: String?
        /// What's in sight, from the top.
        var listed: [String] = []
        var pinned: Set<String> = []
        /// Where back and forward lead, the nearest first.
        var ways: [String] = []
        var beside: [String] = []
        /// Those the person was at. They're kept anyway, and only have to stay right.
        var visited: [String] = []
        /// The one on show, which looks after itself.
        var current: String?

        /// The threads to have ready, in the order to read them.
        func order(within most: Int) -> [String] {
            var known = Set([current].compactMap(\.self))
            func new(_ ids: [String]) -> [String] { ids.filter { known.insert($0).inserted } }
            let first = new([pointed].compactMap(\.self))
            let rest = new(listed.filter(pinned.contains) + ways + beside + listed)
            let chosen = first + rest.prefix(max(0, most - first.count))
            // Without room for any, those of before aren't read again either.
            let others = most > 0 ? visited.filter { $0 != current && !chosen.contains($0) } : []
            return chosen + others
        }
    }

    /// What tells that a thread isn't as it was when it was read.
    struct Version: Equatable, Sendable {
        let attentionAt, since: Date
        let readAt: Date?
        let isRunning: Bool
        let updatedAt: Date

        init(_ thread: ThreadSummary) {
            (attentionAt, readAt) = (thread.attentionAt, thread.readAt)
            since = thread.statusChangedAt ?? .distantPast
            (isRunning, updatedAt) = (thread.state == .running, thread.updatedAt)
        }

        /// While an agent works there's something new all the time. The one who opens the thread
        /// gets it at once, so it's only read again now and then, or if the pointer is on it.
        func isOutdated(by next: Version, after time: Duration, isPointed: Bool) -> Bool {
            if (attentionAt, since, isRunning) != (next.attentionAt, next.since, next.isRunning) { return true }
            if readAt != next.readAt { return true }
            return updatedAt != next.updatedAt && (isPointed || time > Self.patience)
        }

        private static let patience = Duration.seconds(30)
    }

    private struct Reading {
        let version: Version
        let time: ContinuousClock.Instant
        let hasWorked: Bool
    }

    weak var places: AppPlaces?
    /// How high the room for a thread is.
    var height = 1000.0
    var isOn = false { didSet { if isOn != oldValue { lookSoon() } } }

    private let conversations: PageConversation
    private unowned let board: ThreadBoard
    private let profileID: String
    private let supply: () -> ReadingRoom.Supply
    /// How often each is in sight.
    private var seen: [Place: [String: Int]] = [:]
    private var orders: [Place: () -> [String]] = [:]
    private var pointed: String?
    private var readings: [String: Reading] = [:]
    private var plan: [String] = []
    private var busy: Set<String> = []
    private var room = ReadingRoom(.init())
    private var look: Task<Void, Never>?
    private var staging: Task<Void, Never>?
    private var typing: (any NSObjectProtocol)?
    private var pressure: (any DispatchSourceMemoryPressure)?
    private static let restTime = Duration.seconds(60)
    /// Until when the system needs the memory for others.
    private var rest = ContinuousClock.now

    init(
        conversations: PageConversation, board: ThreadBoard, profileID: String,
        supply: @escaping () -> ReadingRoom.Supply = { Supplies.shared.now },
        pressure: (any DispatchSourceMemoryPressure)? = DispatchSource.makeMemoryPressureSource(
            eventMask: [.warning, .critical], queue: .main)
    ) {
        self.conversations = conversations
        self.board = board
        self.profileID = profileID
        self.supply = supply
        self.pressure = pressure
        pressure?.setEventHandler { [weak self] in MainActor.assumeIsolated { self?.letGo() } }
        pressure?.activate()
        typing = NotificationCenter.default.addObserver(
            forName: UITextView.textDidChangeNotification, object: nil, queue: .main
        ) { [weak conversations] _ in MainActor.assumeIsolated { conversations?.typedAt = .now } }
    }

    isolated deinit { typing.map(NotificationCenter.default.removeObserver) }

    // MARK: - What's in sight

    func see(_ id: String, in place: Place) {
        seen[place, default: [:]][id, default: 0] += 1
        lookSoon()
    }

    func lose(_ id: String, in place: Place) {
        let count = seen[place]?[id] ?? 0
        seen[place]?[id] = count > 1 ? count - 1 : nil
        lookSoon()
    }

    /// The pointer came to a thread, or left it.
    func point(at id: String, _ isOn: Bool) {
        if isOn { pointed = id } else if pointed == id { pointed = nil } else { return }
        if isOn { lookNow() } else { stageSoon() }
    }

    /// How the threads of a place follow each other there, with those out of sight.
    func order(_ place: Place, _ ids: @escaping () -> [String]) {
        orders[place] = ids
        lookSoon()
    }

    /// The system wants its memory back.
    func letGo() {
        rest = .now + Self.restTime
        plan = []
        readings = [:]
        conversations.letGo()
        staging?.cancel()
        look?.cancel()
        look = Task { [weak self] in
            guard (try? await Task.sleep(for: Self.restTime)) != nil else { return }
            self?.lookNow()
        }
    }

    // MARK: - Choosing

    /// Once what changes now has come to rest, such as a list that's scrolled.
    func lookSoon() {
        // It looks by itself once that's over.
        guard .now >= rest else { return }
        look?.cancel()
        look = Task { [weak self] in
            guard (try? await Task.sleep(for: .milliseconds(200))) != nil else { return }
            self?.lookNow()
        }
    }

    private func lookNow() {
        guard .now >= rest else { return }
        look?.cancel()
        look = nil
        guard isOn else { return }
        room = ReadingRoom(supply())
        plan = withObservationTracking {
            sight.order(within: room.threads)
        } onChange: { [weak self] in
            Task { @MainActor in self?.lookSoon() }
        }
        conversations.keepAhead(Set(plan).union(busy))
        stageSoon()
        fill()
    }

    /// Once the pointer rests: it may only pass over a thread on its way.
    private func stageSoon() {
        guard room.left + room.next > 0 else { return }
        staging?.cancel()
        staging = Task { [weak self] in
            var pause = Duration.milliseconds(60)
            repeat {
                guard (try? await Task.sleep(for: pause)) != nil else { return }
                pause = .milliseconds(200)
            } while self.map { !$0.conversations.isIdle } == true
            guard let self else { return }
            let ready = plan.filter {
                (conversations.known($0) ?? conversations.readied($0))?.isPrepared == true
            }
            conversations.stage(
                Self.stage(
                    ready: ready, pointed: pointed, visited: conversations.visited,
                    current: conversations.current?.threadID,
                    now: conversations.staged.map(\.threadID), room))
        }
    }

    /// The threads to have laid out besides the one on show. Those that are stay for as long as
    /// they may, since each takes its time.
    static func stage(
        ready: [String], pointed: String?, visited: [String], current: String?, now: [String],
        _ room: ReadingRoom
    ) -> [String] {
        let left = visited.filter { $0 != current }.prefix(room.left)
        let others = ready.filter { $0 != current && !left.contains($0) }
        let next = others.filter { $0 == pointed } + others.filter { $0 != pointed && now.contains($0) }
            + others.filter { $0 != pointed && !now.contains($0) }
        return Array([current].compactMap(\.self) + left + next.prefix(room.next))
    }

    private var sight: Sight {
        guard board.session?.profile.id == profileID else { return Sight() }
        var sight = Sight(pointed: pointed, visited: conversations.visited)
        // The last one may still be at hand while a list or a card shows.
        if let current = conversations.current, current.isFollowed { sight.current = current.threadID }
        sight.pinned = Set(board.threads.filter(\.isPinned).map(\.id))
        if let places {
            let card = places.tab == .inbox ? places.cardInInbox?.threadID : nil
            sight.listed = [card].compactMap(\.self) + seen(in: .list(places.tab))
            sight.beside = seen(in: .side)
            let ways = [places.ways(.back).first, places.ways(.forward).first]
            sight.ways = ways.compactMap { $0.flatMap { places.journey.stops[$0].thread?.threadID } }
        }
        return sight
    }

    private func seen(in place: Place) -> [String] {
        guard let seen = seen[place], !seen.isEmpty else { return [] }
        let order = orders[place]?() ?? []
        let known = Set(order)
        return order.filter { seen[$0] != nil } + seen.keys.filter { !known.contains($0) }.sorted()
    }

    // MARK: - Reading

    private func fill() {
        while busy.count < room.atOnce, let (id, thread) = next() {
            busy.insert(id)
            // What the person does comes first.
            Task(priority: .utility) {
                await read(thread)
                busy.remove(id)
                fill()
            }
        }
    }

    private func next() -> (String, ThreadSummary)? {
        guard isOn, .now >= rest else { return nil }
        let threads = Dictionary(board.threads.map { ($0.id, $0) }) { first, _ in first }
        for id in plan where !busy.contains(id) {
            if let thread = threads[id] ?? board.thread(id), isDue(thread) { return (id, thread) }
        }
        return nil
    }

    private func isDue(_ thread: ThreadSummary) -> Bool {
        let known = conversations.known(thread.id) ?? conversations.readied(thread.id)
        if known?.isFollowed == true { return false }
        guard let last = readings[thread.id] else { return true }
        // One that couldn't be read is left alone until there's something new.
        if last.hasWorked, known?.isPrepared != true { return true }
        return last.version.isOutdated(
            by: Version(thread), after: last.time.duration(to: .now), isPointed: pointed == thread.id)
    }

    private func read(_ thread: ThreadSummary) async {
        guard await isCalm(for: thread.id) else { return }
        let reference = ThreadReference(
            profileID: profileID, threadID: thread.id, projectID: thread.projectID)
        let version = Version(thread)
        guard let conversation = conversations.ready(reference) else { return note(version, of: thread, false) }
        let hasWorked = await conversation.prepare()
        // Somebody came, and reads it.
        guard !conversation.isFollowed else { return }
        note(version, of: thread, hasWorked)
        stageSoon()
        if hasWorked, room.hasCards { await conversation.prepareCards(in: height, most: 12) }
    }

    private func note(_ version: Version, of thread: ThreadSummary, _ hasWorked: Bool) {
        readings[thread.id] = Reading(version: version, time: .now, hasWorked: hasWorked)
    }

    /// Waits while the thread on show loads or moves. What the pointer is on doesn't.
    private func isCalm(for id: String) async -> Bool {
        while !conversations.isIdle {
            if pointed == id { break }
            guard isOn, (try? await Task.sleep(for: .milliseconds(200))) != nil else { return false }
        }
        return isOn
    }
}

extension EnvironmentValues {
    @Entry var threadsAhead: ThreadsAhead?
    /// Where the threads in here are.
    @Entry var threadsPlace = ThreadsAhead.Place.side
}

extension View {
    /// Has the thread this leads to be ready while this is in sight, and sooner than others
    /// once the pointer is on it.
    func readiesThread(_ id: String?) -> some View { modifier(ReadiesThread(id: id)) }
}

private struct ReadiesThread: ViewModifier {
    @Environment(\.threadsAhead) private var ahead
    @Environment(\.threadsPlace) private var place
    /// Nil for what leads to none.
    let id: String?

    func body(content: Content) -> some View {
        content
            .onAppear { if let id { ahead?.see(id, in: place) } }
            .onDisappear {
                guard let id else { return }
                ahead?.lose(id, in: place)
                ahead?.point(at: id, false)
            }
            // Of who only looks at something, Apple Vision Pro tells nobody.
            .onHover { isOn in if let id { ahead?.point(at: id, isOn) } }
    }
}

/// Has a window read ahead while it's there.
struct ReadsAhead: ViewModifier {
    @Environment(AppPlaces.self) private var places
    @Environment(\.scenePhase) private var phase
    let shell: WebShell

    func body(content: Content) -> some View {
        content
            .environment(\.threadsAhead, shell.ahead)
            .onChange(of: ObjectIdentifier(shell), initial: true) { shell.ahead.places = places }
            .onChange(of: shell.room, initial: true) { _, room in shell.ahead.height = room }
            .onChange(of: phase, initial: true) { _, phase in shell.ahead.isOn = phase != .background }
            .onDisappear { shell.ahead.isOn = false }
    }
}
