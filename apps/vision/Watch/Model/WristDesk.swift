import Foundation
import Observation
import WidgetKit

/// What waits, and the person's answers on their way.
///
/// The server holds every answer and message for a few seconds, in which it can be
/// taken back. So it goes out even if the wrist is down again by then.
@MainActor
@Observable
final class WristDesk {
    enum Page: Hashable {
        case talk
        case stop(Attention.Stop.ID)
        /// All coordinators together, after the last card.
        case flock
    }

    /// What's open over the pages.
    enum Place: Hashable {
        case mates
        case mate(String)
    }

    /// What the person came for, by a tap on the face or on the iPhone's Live Activity.
    enum Goal: Equatable {
        case entry(Attention.Entry.ID)
        /// Whatever waits.
        case first
        case flock

        init(_ link: URL) {
            let items = URLComponents(url: link, resolvingAgainstBaseURL: false)?.queryItems
            if let id = items?.first(where: { $0.name == "entry" })?.value {
                self = .entry(id)
            } else {
                self = link.host() == AppLink.projects.host() ? .flock : .first
            }
        }
    }

    /// One of those who look after a project.
    struct Mate: Equatable, Identifiable {
        let id: String
        let name: String
        let look: ThreadLook
        let headline: String?
        let pace: Pace
        var water: WaterLayers?
    }

    /// What just went to the server and can still be taken back.
    struct Sent: Equatable {
        /// "Teal sent", or whom it's for.
        let title: String
        /// The person's own words.
        var words: String?
        /// Who is next.
        var next: String?
        var water: WaterLayers?
        fileprivate let number: Int
    }

    /// The person's own words, and whom they're for.
    struct Words: Codable, Equatable {
        let text: String
        /// What they answer, if they do.
        var entryID: Attention.Entry.ID?
        let threadID: String
        let name: String
    }

    enum Problem: Equatable {
        /// This watch has lost its way in, which only the iPhone can give it.
        case needsPhone
        /// The server has no bb-decisions, or one from before the queue.
        case noQueue
        case unreachable
    }

    private(set) var hasServer = false
    /// Without what was just answered. Nil until it was read.
    private(set) var attention: Attention?
    private(set) var coordinators: [ServerLink.Coordinator] = []
    /// The threads' colours, as far as the server said them. They stay once a card is gone, as the
    /// talk may go on about it.
    private var hues: [String: Int] = [:]
    /// Nil for a server without it.
    private(set) var water: WristWater?
    /// When the server last said what waits.
    private(set) var readAt: Date?
    private(set) var problem: Problem?
    private(set) var sent: Sent?
    /// Why something didn't go out, or couldn't be taken back.
    var failure: String?
    /// What didn't go out, to be sent once more. It stays on the watch until then.
    private(set) var unsent: Words?
    var page = Page.talk
    var path: [Place] = []
    #if DEBUG
        /// One more for each UI test; see `Rehearsal`.
        var beginsAnew = 0
        /// Whether the wrist is down, for a test.
        var isLowered = false
    #endif

    @ObservationIgnored var holdTime = AttentionAnswer.holdTime
    /// How long cards wait for their pictures.
    @ObservationIgnored var pictureTime = Thumbnails.patience
    @ObservationIgnored var feel: (Feeling) -> Void = { $0.play() }
    /// Told what was answered here, or taken back.
    @ObservationIgnored var onAnswer: (Attention.Entry.ID, String, _ isUndone: Bool) -> Void = { _, _, _ in }
    /// Told when the server no longer takes this watch.
    @ObservationIgnored var onLost: () -> Void = {}

    @ObservationIgnored private var server: (any WristServer)?
    @ObservationIgnored private let kept: Kept
    /// As it was read, with what was answered since.
    @ObservationIgnored private var latest: Attention?
    @ObservationIgnored private var answered: [Attention.Entry.ID: Progress] = [:]
    @ObservationIgnored private var seen: Set<Attention.Entry.ID>?
    @ObservationIgnored private var hold: Hold?
    @ObservationIgnored private var expiry: Task<Void, Never>?
    @ObservationIgnored private var leftAt: Date?
    /// What isn't known here yet. The iPhone may have heard of it first.
    @ObservationIgnored private var goal: Goal?
    @ObservationIgnored private var count = 0
    /// The server that's being asked. A new one needn't wait for the last.
    @ObservationIgnored private var asked: (any WristServer)?

    private enum Progress {
        case underWay
        case arrived(ContinuousClock.Instant)
    }

    private struct Hold {
        let number: Int
        var entryID: Attention.Entry.ID?
        /// Where the person was, to be there again after taking it back.
        let page: Page
        var words: Words?
        var isTakenBack = false
        /// Nil until the server has it.
        var takeBack: (@MainActor () async throws -> String?)?
    }

    /// After this long, whoever looks again begins with the talk.
    private static let absence: TimeInterval = 120
    private static let coordinatorsAge: TimeInterval = 5 * 60

    init(kept: Kept = .shared) { self.kept = kept }

    /// Begins with a server, or without one.
    func attach(_ server: (any WristServer)?) {
        self.server = server
        hasServer = server != nil
        expiry?.cancel()
        (hold, sent, failure, problem, seen) = (nil, nil, nil, nil, nil)
        answered = [:]
        latest = server == nil ? nil : kept.attention
        readAt = latest == nil ? nil : kept.read(.queue)?.time
        coordinators = server == nil ? [] : kept.coordinators
        water = nil
        hues = [:]
        learn(latest)
        learn(coordinators.compactMap(\.look))
        unsent = server == nil ? nil : kept.unsent
        if unsent != nil { failure = "Not sent." }
        if let server, let work = kept.read(.work)?.data { Task { await show(work, of: server) } }
        attention = nil
        show()
        goToTalk()
    }

    // MARK: - What to show

    var stops: [Attention.Stop] { attention?.stops ?? [] }
    var paces: [Pace] { (attention ?? Attention()).paces(of: coordinators) }

    var mates: [Mate] {
        let known = Dictionary(
            coordinators.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return paces.compactMap { pace in
            known[pace.id].map {
                let name = $0.title ?? "Coordinator"
                return Mate(
                    id: $0.id, name: name.withoutCoordinator,
                    look: $0.look ?? ThreadLook(threadID: $0.id, name: name, isAlone: true),
                    headline: $0.headline, pace: pace, water: water?.own[pace.id])
            }
        }
    }

    /// The first of a coordinator's cards.
    func stop(for threadID: String) -> Attention.Stop? {
        stops.first { stop in stop.entries.contains { $0.belongs(to: threadID) } }
    }

    func goToTalk() {
        page = .talk
        path = []
    }

    /// What the talk is about, if it waits.
    func stop(about subject: OpenLine.Subject?) -> Attention.Stop? {
        guard let subject else { return nil }
        guard let id = subject.entryID else { return stop(for: subject.threadID) }
        return stops.first { $0.entries.contains { $0.id == id } }
    }

    func mate(about subject: OpenLine.Subject?) -> Mate? {
        subject.flatMap { subject in mates.first { $0.id == subject.threadID } }
    }

    /// The colour of what the talk is about, if it's known.
    func hue(about subject: OpenLine.Subject?) -> Int? { subject.flatMap { hues[$0.threadID] } }

    /// Asks for that of a thread that's neither a coordinator nor waits.
    func learnHue(about subject: OpenLine.Subject?) async {
        struct Covers: Decodable { let covers: KnownElements<ThreadLook> }
        guard let server, let id = subject?.threadID, hues[id] == nil,
            let data = try? await server.cover(of: id),
            let read = try? PluginAnswer.result(Covers.self, data), isStill(server)
        else { return }
        learn(read.covers.elements)
    }

    private func learn(_ attention: Attention?) {
        guard let attention else { return }
        let entries = attention.entries + (attention.later ?? []).map(\.entry)
        learn(entries.flatMap { [$0.look, $0.coordinator?.look] }.compactMap(\.self))
    }

    private func learn(_ looks: [ThreadLook]) {
        for look in looks where hues[look.threadID] != look.hue { hues[look.threadID] = look.hue }
    }

    /// Goes there now, or once the server said what waits.
    func open(_ goal: Goal) {
        // Whoever comes for something doesn't begin with the talk.
        leftAt = nil
        self.goal = reach(goal) ? nil : goal
    }

    private func reach(_ goal: Goal) -> Bool {
        switch goal {
        case .entry(let id):
            guard let stop = stops.first(where: { $0.entries.contains { $0.id == id } })
            else { return false }
            go(to: stop)
        case .first:
            guard let stop = stops.first else { return false }
            go(to: stop)
        case .flock: goToFlock()
        }
        return true
    }

    private func goToFlock() {
        page = .flock
        path = []
    }

    func go(to stop: Attention.Stop) {
        page = .stop(stop.id)
        path = []
    }

    /// The person looks away or back.
    func isSeen(_ isSeen: Bool) {
        if !isSeen {
            leftAt = leftAt ?? .now
        } else if let left = leftAt {
            leftAt = nil
            if -left.timeIntervalSinceNow > Self.absence, sent == nil { goToTalk() }
        }
    }

    // MARK: - Reading

    func refresh() async {
        guard let server, asked !== server else { return }
        asked = server
        defer { if asked === server { asked = nil } }
        let began = ContinuousClock.now
        do {
            let data = try await server.queue()
            let attention = try PluginAnswer.result(Attention.self, data)
            guard isStill(server) else { return }
            kept.write(data, as: .queue)
            // Before the cards that have them, for none to change while one looks.
            await Thumbnails.follow(attention, with: coordinators.compactMap(\.look), within: pictureTime) {
                try await server.picture($0)
            }
            guard isStill(server) else { return }
            problem = nil
            readAt = .now
            receive(attention, asOf: began)
        } catch {
            guard isStill(server), !(error is CancellationError) else { return }
            let problem = Self.problem(error)
            if problem == .needsPhone, self.problem != .needsPhone { onLost() }
            self.problem = problem
            goal = nil
            return
        }
        let age = kept.read(.coordinators).map { -$0.time.timeIntervalSinceNow }
        if coordinators.isEmpty || (age ?? .infinity) > Self.coordinatorsAge {
            await refreshCoordinators()
        }
        let workAge = kept.read(.work).map { -$0.time.timeIntervalSinceNow }
        if water == nil || (workAge ?? .infinity) > Self.coordinatorsAge { await refreshWater() }
    }

    /// A watch may be handed another server while the last one still answers.
    private func isStill(_ server: any WristServer) -> Bool {
        self.server === server
    }

    private func refreshCoordinators() async {
        guard let server, let data = try? await server.coordinatorList(),
            let list = try? ServerLink.coordinators(in: data), isStill(server)
        else { return }
        kept.write(data, as: .coordinators)
        coordinators = list
        learn(list.compactMap(\.look))
    }

    private func refreshWater() async {
        guard let server, let data = try? await server.workList(),
            (try? ServerLink.water(in: data)) != nil, isStill(server)
        else { return }
        kept.write(data, as: .work)
        await show(data, of: server)
    }

    private func show(_ work: Data, of server: any WristServer) async {
        let next = await WristWater.read(work)
        if isStill(server), let next, next != water { water = next }
    }

    static func problem(_ error: any Error) -> Problem {
        switch error {
        case ServerLink.Failure.needsApp, ServerLink.Failure.status(401),
            ServerLink.Failure.status(403):
            .needsPhone
        case ServerLink.Failure.status(404), ServerLink.Failure.status(501), is DecodingError:
            .noQueue
        default: .unreachable
        }
    }

    private func receive(_ next: Attention, asOf time: ContinuousClock.Instant) {
        // A read that began before an answer arrived still has the question.
        answered = answered.filter {
            if case .arrived(let arrival) = $0.value { arrival > time } else { true }
        }
        let known = seen
        seen = Set(next.entries.map(\.id))
        latest = next
        learn(next)
        show()
        if let goal {
            self.goal = nil
            // It may be answered by now.
            if !reach(goal), !reach(.first) { goToFlock() }
        }
        let new = known.map { known in next.entries.filter { !known.contains($0.id) } } ?? []
        if let first = new.min(by: Attention.Entry.comesBefore) {
            feel(first.kind.tone == .red ? .stuck : .new)
        }
    }

    private func show() {
        let shown = latest?.settling(Set(answered.keys))
        guard shown != attention else { return }
        let before = stops.map(\.id)
        attention = shown
        let after = stops
        if case .stop(let id) = page {
            page = Attention.successor(of: id, in: after, before: before)
                .map { .stop($0) } ?? .flock
        } else if page == .flock, before.isEmpty, !after.isEmpty, sent == nil {
            // Whoever sees that nothing waits sees what comes.
            page = .stop(after[0].id)
        }
        if before != after.map(\.id) { WidgetCenter.shared.reloadAllTimelines() }
    }

    // MARK: - Answering

    func give(_ answer: AttentionAnswer, to entry: Attention.Entry, saying receipt: String) async {
        await give(answer, to: entry, as: receipt, words: nil)
    }

    /// Answers in the person's own words. Where words aren't an answer, they go to
    /// the coordinator.
    func say(_ words: String, about entry: Attention.Entry) async {
        guard let text = words.trimmed else { return }
        if let answer = entry.reply(text) {
            await give(
                answer, to: entry, as: "To \(entry.name)",
                words: Words(text: text, entryID: entry.id, threadID: entry.ownerID, name: entry.name))
        } else {
            await say(text, to: entry.ownerID, called: entry.name)
        }
    }

    /// Tries once more what didn't go out. A question that's gone by now was for whoever
    /// asked it.
    func sendAgain() async {
        guard let words = unsent else { return }
        forgetUnsent()
        if let entry = attention?.entries.first(where: { $0.id == words.entryID }) {
            await say(words.text, about: entry)
        } else {
            await say(words.text, to: words.threadID, called: words.name)
        }
    }

    func forgetUnsent() {
        unsent = nil
        kept.remove(.unsent)
    }

    private func keep(_ words: Words) {
        unsent = words
        if let data = try? JSONEncoder().encode(words) { kept.write(data, as: .unsent) }
    }

    func writeDown(_ sound: Data) async throws -> String {
        guard let server else { throw ServerLink.Failure.needsApp }
        return try await server.writeDown(sound)
    }

    func say(_ words: String, to threadID: String, called name: String) async {
        guard let words = words.trimmed.map({ Words(text: $0, threadID: threadID, name: name) })
        else { return }
        guard let server, sent == nil else { return refuse(words) }
        let number = begin(nil, as: "To \(name)", words: words, water: water?.own[threadID])
        await run(number) { [holdTime] in
            let time = Date.now.addingTimeInterval(holdTime)
            guard let id = try await server.say(words.text, to: threadID, at: time) else { return nil }
            return {
                try await server.unsay(id, to: threadID)
                return nil
            }
        }
    }

    private func give(
        _ answer: AttentionAnswer, to entry: Attention.Entry, as title: String, words: Words?
    ) async {
        guard let server, sent == nil, answered[entry.id] == nil else {
            if let words { refuse(words) }
            return
        }
        answered[entry.id] = .underWay
        let number = begin(entry.id, as: title, words: words, water: water?.own[entry.ownerID])
        await run(number) { [weak self] in
            let receipt = try await server.answer(answer)
            guard receipt.ok else { throw Refusal(reason: receipt.reason) }
            self?.answered[entry.id] = .arrived(.now)
            self?.onAnswer(entry.id, title, false)
            guard let id = receipt.answerId else { return nil }
            return {
                let receipt = try await server.takeBack(id)
                if receipt.ok { self?.onAnswer(entry.id, title, true) }
                return receipt.ok ? nil : receipt.reason ?? "It’s out already."
            }
        }
    }

    private struct Refusal: Error, LocalizedError {
        let reason: String?
        var errorDescription: String? { reason ?? "The server refused it." }
    }

    private func begin(
        _ entryID: Attention.Entry.ID?, as title: String, words: Words?, water: WaterLayers?
    ) -> Int {
        count += 1
        failure = nil
        hold = Hold(number: count, entryID: entryID, page: page, words: words)
        // Moves on to the next card, which stands behind it.
        if entryID != nil { show() }
        let next: Attention.Stop? =
            if case .stop(let id) = page { stops.first { $0.id == id } } else { nil }
        sent = Sent(
            title: title, words: words?.text, next: entryID == nil ? nil : next?.name, water: water,
            number: count)
        return count
    }

    /// Sends it, and leaves it to be taken back for a while. `send` returns the way to
    /// do so.
    private func run(
        _ number: Int, _ send: @MainActor () async throws -> (@MainActor () async throws -> String?)?
    ) async {
        do {
            let takeBack = try await send()
            guard hold?.number == number else { return }
            hold?.takeBack = takeBack
            if hold?.isTakenBack == true { return await undo() }
            // The time begins once the server has it, as it does there.
            expiry = Task { [weak self, holdTime] in
                if takeBack != nil { try? await Task.sleep(for: .seconds(holdTime)) }
                if !Task.isCancelled { await self?.finish(number) }
            }
        } catch {
            guard let hold, hold.number == number else { return }
            // One taken back that didn't get through is what the person wanted.
            if !hold.isTakenBack, let words = hold.words { keep(words) }
            restore(hold, because: hold.isTakenBack ? nil : error.localizedDescription)
        }
    }

    private func finish(_ number: Int) async {
        guard let hold, hold.number == number, !hold.isTakenBack else { return }
        self.hold = nil
        sent = nil
        feel(.sent)
        await refresh()
    }

    func undo() async {
        guard let hold else { return }
        expiry?.cancel()
        self.hold?.isTakenBack = true
        sent = nil
        // Otherwise the server hasn't said yet that it has it.
        guard let takeBack = hold.takeBack else { return }
        do {
            if let reason = try await takeBack() {
                self.hold = nil
                fail(reason)
            } else {
                restore(hold, because: nil)
            }
        } catch {
            self.hold = nil
            fail(error.localizedDescription)
        }
    }

    private func restore(_ hold: Hold, because reason: String?) {
        self.hold = nil
        sent = nil
        if let id = hold.entryID { answered[id] = nil }
        show()
        if case .stop(let id) = hold.page, stops.contains(where: { $0.id == id }) {
            page = hold.page
        }
        reason.map(fail)
    }

    /// Nothing can go out right now.
    private func refuse(_ words: Words) {
        keep(words)
        fail("Not sent.")
    }

    private func fail(_ reason: String) {
        failure = reason
        feel(.failed)
    }
}

extension Kept {
    fileprivate var unsent: WristDesk.Words? {
        read(.unsent).flatMap { try? JSONDecoder().decode(WristDesk.Words.self, from: $0.data) }
    }
}
