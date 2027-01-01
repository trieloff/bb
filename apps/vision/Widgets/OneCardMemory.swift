import Foundation

/// What the widgets know, kept where the app finds it, too. Only what runs for the
/// widgets writes it.
struct OneCardMemory: Codable, Sendable {
    /// Why there's nothing to show.
    enum Need: String, Codable, Sendable {
        case server, signIn
        /// The server's Decisions plugin has no queue, or there's none.
        case plugin
    }

    /// An answer given on a widget, as the server can't say it this well.
    struct Given: Codable, Equatable, Sendable {
        let answerID: String
        let entryID: String
        let threadID: String
        var coordinatorID: String?
        /// Who asked.
        let name: String
        /// The look of the thread with that name; nil if it isn't known.
        var look: ThreadLook?
        /// "Teal sent".
        let words: String
        let sendsAt: Date
        let at: Date
        /// There if it was one of the small things, ticked off.
        var thing: Thing?
    }

    /// What a small thing said, and what its place on the list goes by. The server
    /// leaves it out once it's done.
    struct Thing: Codable, Equatable, Sendable {
        let text: String
        let waiting: Int
        let since: Date

        init(_ entry: Attention.Entry) {
            text = entry.short ?? entry.text
            waiting = entry.waiting
            since = entry.since
        }
    }

    /// Why the last tap came to nothing.
    struct Trouble: Codable, Equatable, Sendable {
        let name: String
        /// Of the thread with that name; nil if it isn't known.
        var look: ThreadLook?
        let words: String
        let reason: String
        let at: Date
    }

    struct Kept: Codable, Sendable {
        let answer: Data
        let readAt: Date
    }

    var server: ServerProfile?
    var need: Need?
    /// The server's answer, as it came.
    var queue: Data?
    var readAt: Date?
    /// Whether the server didn't answer when it was last asked.
    var hasFailed = false
    /// The answer about all coordinators, as it came.
    var flock: Data?
    var flockReadAt: Date?
    /// The answer about the week's work, as it came. A server may have none.
    var work: Data?
    var workReadAt: Date?
    /// The answers about who's at work and what comes, as they came, by whose they are. A
    /// server may have none.
    var next: [String: Kept] = [:]
    var given: [Given] = []
    var trouble: Trouble?
    /// What a widget shows now, by whose things it has; see `OneCardPlan.gist`.
    var shown: [String: String] = [:]

    var attention: Attention? {
        queue.flatMap { try? PluginAnswer.result(Attention.self, $0) }
    }

    var coordinators: [ServerLink.Coordinator] {
        flock.flatMap { try? ServerLink.coordinators(in: $0) } ?? []
    }

    /// Nil if it wasn't read within the hour before `now`.
    func next(for coordinatorID: String?, at now: Date) -> OneCardNext? {
        next[OneCardPlan.key(coordinatorID)].flatMap { kept in
            now.timeIntervalSince(kept.readAt) < OneCardPlan.patience
                ? try? PluginAnswer.result(OneCardNext.self, kept.answer) : nil
        }
    }

    var water: Water? { work.flatMap { try? ServerLink.water(in: $0) } }

    // MARK: - On the device

    private static var file: URL? {
        guard let id = AppGroup.id,
            let folder = FileManager.default.containerURL(
                forSecurityApplicationGroupIdentifier: id)
        else { return nil }
        // The system may clear these, and leaves them out of backups.
        return folder.appending(path: "Library/Caches/OneCard.json")
    }

    static func load() -> Self {
        guard let file, let data = try? Data(contentsOf: file) else { return Self() }
        return (try? JSONDecoder().decode(Self.self, from: data)) ?? Self()
    }

    func save() {
        guard let file = Self.file, let data = try? JSONEncoder().encode(self) else { return }
        try? FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        // Widgets are read anew while the device is locked, too.
        try? data.write(
            to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}

/// Asks the server for the widgets, once for all that want to know at the same time.
actor OneCardReader {
    static let shared = OneCardReader()

    /// The coordinators' lines have one value a day, but what they say of themselves
    /// changes with every turn.
    private static let flockAge: TimeInterval = 3 * 60 * 60
    private static let headlineAge: TimeInterval = 10 * 60
    private static let workAge: TimeInterval = 60 * 60
    /// Answering several things one after the other changes little of it.
    private static let nextAge: TimeInterval = 60

    private var underWay: Task<OneCardMemory, Never>?
    /// Stays signed in for as long as the system lets the widgets run.
    private var link: ServerLink?

    /// For a widget with all, or with one coordinator.
    func read(for coordinatorID: String? = nil) async -> OneCardMemory {
        async let next: Void = readNext(for: coordinatorID)
        _ = await readQueue(isForOne: coordinatorID != nil)
        await next
        return OneCardMemory.load()
    }

    private func readQueue(isForOne: Bool) async -> OneCardMemory {
        if let underWay { return await underWay.value }
        let task = Task { await ask(flockAge: isForOne ? Self.headlineAge : Self.flockAge) }
        underWay = task
        defer { underWay = nil }
        return await task.value
    }

    private func readNext(for coordinatorID: String?) async {
        let key = OneCardPlan.key(coordinatorID)
        let (server, before) = (AppGroup.server, OneCardMemory.load())
        if before.server == server, let kept = before.next[key],
            Date.now.timeIntervalSince(kept.readAt) < Self.nextAge
        {
            return
        }
        do {
            if link == nil || link?.profile != server { link = try ServerLink.current() }
            guard let link else { return }
            let answer = try await link.call(
                "listUpNext", coordinatorID.map { ["coordinatorId": $0] } ?? [:])
            _ = try PluginAnswer.result(OneCardNext.self, answer)
            _ = change {
                // Another server has other threads.
                if $0.server == server { $0.next[key] = .init(answer: answer, readAt: .now) }
            }
        } catch ServerLink.Failure.status(404) {
            _ = change { $0.next[key] = nil }
        } catch {
            // What was read last stays for an hour.
        }
    }

    private func change(_ edit: (inout OneCardMemory) -> Void) -> OneCardMemory {
        var memory = OneCardMemory.load()
        edit(&memory)
        memory.save()
        return memory
    }

    private func ask(flockAge: TimeInterval) async -> OneCardMemory {
        let server = AppGroup.server
        let before = change {
            // Another server has other things waiting.
            if $0.server != server { $0 = OneCardMemory(server: server) }
        }
        do {
            if link == nil || link?.profile != server { link = try ServerLink.current() }
            guard let link else { throw ServerLink.Failure.needsApp }
            let data = try await link.call("listQueue", [String: String]())
            let time = Date.now
            let attention = try PluginAnswer.result(Attention.self, data)
            // A widget is drawn once, so its picture has to be here before.
            async let pictures: Void = Thumbnails.follow(attention) { try await link.picture($0) }
            let isOld = before.flockReadAt.map { time.timeIntervalSince($0) > flockAge } ?? true
            let isWorkOld = before.workReadAt.map { time.timeIntervalSince($0) > Self.workAge } ?? true
            async let coordinators = isOld ? try? link.call("listCoordinators", [String: String]()) : nil
            async let answer = isWorkOld ? try? link.call("listWork", [String: String]()) : nil
            let (flock, work, _) = await (coordinators, answer, pictures)
            return change {
                $0.receive(data, at: time)
                if let work, (try? ServerLink.water(in: work)) != nil {
                    $0.work = work
                    $0.workReadAt = time
                }
                guard let flock, (try? ServerLink.coordinators(in: flock)) != nil else { return }
                $0.flock = flock
                $0.flockReadAt = time
            }
        } catch {
            // It may have been paired anew.
            link = nil
            return change { $0.fail(error) }
        }
    }

    /// Keeps what a widget shows, so that the app only calls when that has changed.
    func shows(_ plan: OneCardPlan, for coordinatorID: String?) {
        _ = change { $0.shown[OneCardPlan.key(coordinatorID)] = plan.gist }
    }

    // MARK: - Answering

    func answer(_ choiceID: String, to entryID: String) async {
        let known = OneCardMemory.load().attention?.entries.first { $0.id == entryID }
        guard let entry = known, let choice = entry.choices.first(where: { $0.id == choiceID }),
            case .answer(let answer) = choice.effect
        else { return }
        let trouble: OneCardMemory.Trouble
        do {
            let receipt = try await GiveAnswer(answer).send()
            if receipt.ok, let given = OneCardMemory.Given(receipt, to: entry, by: choice) {
                _ = change {
                    $0.given = $0.given.filter { $0.sendsAt > .now } + [given]
                    $0.trouble = nil
                }
                return
            }
            trouble = .init(
                name: entry.name, look: entry.shown, words: "Not sent",
                reason: receipt.reason ?? "The server refused it.", at: .now)
        } catch {
            trouble = .init(
                name: entry.name, look: entry.shown, words: "Not sent", reason: error.inShort, at: .now)
        }
        _ = change { $0.trouble = trouble }
    }

    /// Ticks a small thing off, or takes the tick off again.
    func tick(_ entryID: String) async {
        let given = OneCardMemory.load().given.first { $0.entryID == entryID && $0.sendsAt > .now }
        if let given { await takeBack(given.answerID) } else { await answer("done", to: entryID) }
    }

    func takeBack(_ answerID: String) async {
        let given = OneCardMemory.load().given.first { $0.answerID == answerID }
        func trouble(_ words: String, _ reason: String) -> OneCardMemory.Trouble {
            .init(name: given?.name ?? "", look: given?.look, words: words, reason: reason, at: .now)
        }
        var problem: OneCardMemory.Trouble?
        do {
            let receipt = try await TakeBack(answerID).send()
            if !receipt.ok { problem = trouble("Already sent", "") }
        } catch {
            problem = trouble("Not undone", error.inShort)
        }
        _ = change {
            if problem == nil { $0.given.removeAll { $0.answerID == answerID } }
            $0.trouble = problem
        }
    }
}

extension OneCardMemory {
    mutating func receive(_ data: Data, at time: Date) {
        queue = data
        readAt = time
        need = nil
        hasFailed = false
        given.removeAll { $0.sendsAt <= time }
    }

    /// What was read last stays, unless the server is no longer the person's to ask.
    mutating func fail(_ error: any Error) {
        hasFailed = true
        switch error {
        case ServerLink.Failure.needsApp: need = server == nil ? .server : .signIn
        case ServerLink.Failure.status(401), ServerLink.Failure.status(403): need = .signIn
        case ServerLink.Failure.status(404), ServerLink.Failure.status(501), is DecodingError:
            need = .plugin
        default: return
        }
        queue = nil
        readAt = nil
    }
}

extension OneCardMemory.Given {
    fileprivate init?(
        _ receipt: AttentionReceipt, to entry: Attention.Entry, by choice: AttentionChoice
    ) {
        guard let answerID = receipt.answerId, let time = receipt.sendsAt else { return nil }
        self.init(
            answerID: answerID, entryID: entry.id, threadID: entry.threadID,
            coordinatorID: entry.coordinator?.threadID, name: entry.name, look: entry.shown,
            words: choice.receipt.withoutColorCode, sendsAt: Date(timeIntervalSince1970: time / 1000),
            at: .now, thing: entry.kind == .loose ? .init(entry) : nil)
    }
}

extension Error {
    /// For a place with room for a few words.
    fileprivate var inShort: String {
        self is URLError ? "No connection" : localizedDescription
    }
}
