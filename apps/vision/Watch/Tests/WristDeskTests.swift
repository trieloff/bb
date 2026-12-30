import Foundation
import Testing

@testable import BBVisionWatch

/// A server that says what a test has it say, and notes what it's told.
private actor FakeServer: WristServer {
    struct Entry { let id, kind: String; var minutes = 5 }

    var entries: [Entry]
    var refusal: String?
    var failure: (any Error)?
    /// Older plugins say nothing about it.
    let hasWork: Bool
    /// How long an answer takes to arrive.
    var delay = Duration.zero
    /// A thread's picture, which it never sends.
    var hangingPicture: String?
    private(set) var log: [String] = []

    init(_ entries: [Entry], hasWork: Bool = true) {
        self.entries = entries
        self.hasWork = hasWork
    }

    func set(_ entries: [Entry]) { self.entries = entries }
    func refuse(_ reason: String?) { refusal = reason }
    func fail(_ error: (any Error)?) { failure = error }
    func wait(_ delay: Duration) { self.delay = delay }
    func hang(on picture: String) { hangingPicture = picture }

    func picture(_ hash: String) async throws -> Data {
        log.append("picture \(hash)")
        try await Task.sleep(for: .seconds(600))
        return Data()
    }

    func queue() async throws -> Data {
        try? await Task.sleep(for: delay)
        if let failure { throw failure }
        let entries = entries.map { entry in
            [
                "id": entry.id, "kind": entry.kind, "threadId": "thr_\(entry.id)",
                "projectId": "p", "title": "T", "text": "What about \(entry.id)?",
                "coordinator": ["threadId": "thr_harbor", "title": "Harbor Coordinator"],
                "since": (Date.now.timeIntervalSince1970 - Double(entry.minutes) * 60) * 1000,
                "options": [["value": "yes", "label": "Yes"]], "recommended": "yes",
                "multiSelect": false, "allowsText": true, "waiting": 0,
                "source": ["type": "thread"],
            ] as [String: Any]
        }
        return try JSONSerialization.data(withJSONObject: [
            "result": [
                "entries": entries, "held": [], "coordinators": ["total": 3, "working": 1],
                "covers": hangingPicture.map { [["threadId": "thr_harbor", "hue": 40, "picture": $0]] } ?? [],
            ]
        ])
    }

    func coordinatorList() throws -> Data {
        Data(
            """
            {"result": {"coordinators": [
              {"threadId": "thr_pier", "title": "Pier Coordinator", "isWorking": false,
               "headline": "Rests", "metrics": {"mttr": [1, 2, 3]}},
              {"threadId": "thr_lantern", "title": "Lantern Coordinator", "isWorking": true,
               "headline": "Writes the guide", "metrics": {"mttr": [4, null, 3]}},
              {"threadId": "thr_harbor", "title": "Harbor Coordinator", "isWorking": false,
               "headline": "Waits for a colour", "metrics": {"mttr": [2, 9, 3]}}
            ]}}
            """.utf8)
    }

    func cover(of threadID: String) throws -> Data {
        log.append("cover \(threadID)")
        return Data(#"{"result": {"covers": [{"threadId": "\#(threadID)", "hue": 300, "pictures": []}]}}"#.utf8)
    }

    /// One issue of Harbor's and one of Lantern's.
    func workList() throws -> Data {
        guard hasWork else { throw ServerLink.Failure.status(404) }
        let start = Int((Date.now.timeIntervalSince1970 - 3 * 24 * 60 * 60) * 1000)
        return Data(
            """
            {"result": {"key": "k", "readAt": 0, "work": {"start": \(start), "groups": [
              {"issues": [60, -1], "pulls": [], "dropped": [], "threads": []},
              {"issues": [2000, 900], "pulls": [], "dropped": [], "threads": []}],
             "coordinators": [{"threadId": "thr_harbor", "groups": [0]},
                              {"threadId": "thr_lantern", "groups": [1]}]}}}
            """.utf8)
    }

    func answer(_ answer: AttentionAnswer) async throws -> AttentionReceipt {
        try? await Task.sleep(for: delay)
        if let failure { throw failure }
        log.append("answer \(answer.entryID) \(answer.values.first ?? answer.text ?? "")")
        if let refusal { return AttentionReceipt(ok: false, reason: refusal) }
        entries.removeAll { $0.id == answer.entryID }
        return AttentionReceipt(ok: true, answerId: "held_\(answer.entryID)")
    }

    func takeBack(_ answerID: String) -> AttentionReceipt {
        log.append("undo \(answerID)")
        if let refusal { return AttentionReceipt(ok: false, reason: refusal) }
        return AttentionReceipt(ok: true)
    }

    func say(_ words: String, to threadID: String, at time: Date) throws -> String? {
        if let failure { throw failure }
        log.append("say \(words) to \(threadID)")
        return "qmsg"
    }

    func unsay(_ messageID: String, to threadID: String) { log.append("unsay \(messageID)") }

    func writeDown(_ sound: Data) -> String { String(decoding: sound, as: UTF8.self) }
}

@MainActor
struct WristDeskTests {
    private let folder = URL.temporaryDirectory.appending(path: "kept-\(UUID().uuidString)")

    private final class Wrist { var felt: [Feeling] = [] }

    private func desk(
        _ server: FakeServer, holdTime: Double = 0.2, wrist: Wrist = Wrist()
    ) async -> WristDesk {
        let desk = WristDesk(kept: Kept(folder: folder))
        desk.holdTime = holdTime
        desk.feel = { wrist.felt.append($0) }
        desk.attach(server)
        await desk.refresh()
        // The app opens with the talk.
        #expect(desk.page == .talk)
        desk.stops.first.map(desk.go)
        return desk
    }

    private func entry(_ desk: WristDesk, _ id: String) throws -> Attention.Entry {
        try #require(desk.attention?.entries.first { $0.id == id })
    }

    private func give(_ desk: WristDesk, _ id: String) async throws {
        let entry = try entry(desk, id)
        guard case .answer(let answer)? = entry.mainChoice?.effect else {
            Issue.record("No answer is suggested")
            return
        }
        await desk.give(answer, to: entry, saying: "Yes sent")
    }

    private func until(_ isSo: () -> Bool) async {
        let end = ContinuousClock.now + .seconds(30)
        while !isSo(), ContinuousClock.now < end { try? await Task.sleep(for: .milliseconds(10)) }
    }

    @Test func beginsWithWhatIsMostUrgent() async {
        let desk = await desk(FakeServer([.init(id: "a", kind: "question"), .init(id: "b", kind: "stuck")]))
        #expect(desk.stops.map(\.id) == ["b", "a"])
        #expect(desk.page == .stop("b"))
        // Harbor has the cards, Lantern works, and the Pier rests.
        #expect(desk.mates.map(\.name) == ["Harbor", "Lantern", "Pier"])
        #expect(desk.mates[1].pace.state == .working)
    }

    /// It gets its drawing then.
    @Test func showsACardWhosePictureNeverComes() async throws {
        let server = FakeServer([.init(id: "a", kind: "question")])
        // One of its own, as the device keeps those that came.
        let hash = UUID().uuidString.lowercased().replacing("-", with: "")
        await server.hang(on: hash)
        let desk = WristDesk(kept: Kept(folder: folder))
        desk.pictureTime = .milliseconds(200)
        desk.attach(server)
        let began = ContinuousClock.now
        await desk.refresh()
        #expect(desk.stops.map(\.id) == ["a"] && desk.readAt != nil)
        #expect(ContinuousClock.now - began < .seconds(10))
        #expect(await server.log == ["picture \(hash)"], "It wasn't asked for")
        #expect(try entry(desk, "a").shown.picture == hash && !Thumbnails.has(hash))
    }

    @Test func knowsTheColourOfWhatTheTalkIsAbout() async {
        let server = FakeServer([.init(id: "a", kind: "question")])
        await server.hang(on: "none")
        let desk = WristDesk(kept: Kept(folder: folder))
        desk.pictureTime = .milliseconds(10)
        desk.attach(server)
        await desk.refresh()
        let harbor = OpenLine.Subject(threadID: "thr_harbor")
        #expect(desk.hue(about: nil) == nil && desk.hue(about: harbor) == 40)
        // It needn't be asked for, and it stays when the card goes.
        await desk.learnHue(about: harbor)
        await server.set([])
        await desk.refresh()
        #expect(desk.hue(about: harbor) == 40)
        let worker = OpenLine.Subject(threadID: "thr_worker")
        #expect(desk.hue(about: worker) == nil)
        await desk.learnHue(about: worker)
        await desk.learnHue(about: worker)
        #expect(desk.hue(about: worker) == 300)
        #expect(await server.log.filter { $0.hasPrefix("cover") } == ["cover thr_worker"])
    }

    /// As a tap on the face or on the iPhone's Live Activity does.
    private func link(_ path: String) throws -> WristDesk.Goal {
        WristDesk.Goal(try #require(URL(string: "bbvision://\(path)")))
    }

    @Test func opensTheCardThatWasTapped() async throws {
        let server = FakeServer([.init(id: "a", kind: "question"), .init(id: "b", kind: "stuck")])
        let desk = await desk(server)
        desk.open(try link("inbox?thread=thr_a&project=p&entry=a"))
        #expect(desk.page == .stop("a"))
        desk.open(try link("inbox"))
        #expect(desk.page == .stop("b"), "The first that waits")
        desk.open(try link("projects"))
        #expect(desk.page == .flock)
    }

    /// The iPhone may have heard of it before the watch did.
    @Test func opensACardItHasYetToHearOf() async throws {
        let server = FakeServer([.init(id: "a", kind: "question")])
        let desk = await desk(server)
        await server.set([.init(id: "a", kind: "question"), .init(id: "b", kind: "question")])
        desk.open(try link("inbox?entry=b"))
        #expect(desk.page == .stop("a"))
        await desk.refresh()
        #expect(desk.page == .stop("b"))
        // Only once: from here on the person turns the pages.
        desk.goToTalk()
        await desk.refresh()
        #expect(desk.page == .talk)
    }

    @Test func opensWhatWaitsIfTheCardIsGone() async throws {
        let server = FakeServer([.init(id: "a", kind: "question")])
        let desk = await desk(server)
        desk.goToTalk()
        desk.open(try link("inbox?entry=gone"))
        await desk.refresh()
        #expect(desk.page == .stop("a"))
        await server.set([])
        desk.open(try link("inbox?entry=gone"))
        await desk.refresh()
        #expect(desk.page == .flock)
    }

    @Test func forgetsWhatWasTappedIfTheServerIsAway() async throws {
        let server = FakeServer([.init(id: "a", kind: "question")])
        let desk = await desk(server)
        desk.goToTalk()
        await server.fail(URLError(.notConnectedToInternet))
        desk.open(try link("inbox?entry=b"))
        await desk.refresh()
        await server.fail(nil)
        await desk.refresh()
        #expect(desk.page == .talk)
    }

    @Test func goesOnToTheNextCardOnceAnAnswerIsOut() async throws {
        let server = FakeServer([.init(id: "a", kind: "question", minutes: 9), .init(id: "b", kind: "question")])
        let wrist = Wrist()
        let desk = await desk(server, wrist: wrist)
        try await give(desk, "a")
        #expect(desk.sent?.title == "Yes sent")
        #expect(desk.sent?.next == "Harbor")
        #expect(desk.page == .stop("b"))
        #expect(wrist.felt.isEmpty, "It isn't out yet")
        await until { wrist.felt == [.sent] }
        #expect(desk.sent == nil)
        #expect(wrist.felt == [.sent])
        #expect(await server.log == ["answer a yes"])
    }

    @Test func takesAnAnswerBack() async throws {
        let server = FakeServer([.init(id: "a", kind: "question", minutes: 9), .init(id: "b", kind: "question")])
        let wrist = Wrist()
        let desk = await desk(server, holdTime: 3, wrist: wrist)
        var told: [String] = []
        desk.onAnswer = { told.append("\($0) \($1)\($2 ? ", undone" : "")") }
        try await give(desk, "a")
        await desk.undo()
        #expect(told == ["a Yes sent", "a Yes sent, undone"])
        #expect(desk.sent == nil)
        #expect(desk.page == .stop("a"), "Back where the person was")
        #expect(desk.stops.map(\.id) == ["a", "b"])
        #expect(await server.log.last == "undo held_a")
        #expect(wrist.felt.isEmpty)
    }

    @Test func takesBackWhatTheServerDoesNotHaveYet() async throws {
        let server = FakeServer([.init(id: "a", kind: "question")])
        let desk = await desk(server, holdTime: 3)
        await server.wait(.milliseconds(150))
        let entry = try entry(desk, "a")
        async let answering: Void = desk.give(entry.pick(["yes"]), to: entry, saying: "Yes sent")
        await until { desk.sent != nil }
        await desk.undo()
        #expect(desk.sent == nil)
        await answering
        #expect(await server.log == ["answer a yes", "undo held_a"])
        #expect(desk.stops.map(\.id) == ["a"])
        #expect(desk.failure == nil)
    }

    @Test func saysWhyAnAnswerDidNotGoOut() async throws {
        let server = FakeServer([.init(id: "a", kind: "question")])
        let wrist = Wrist()
        let desk = await desk(server, wrist: wrist)
        await server.refuse("Nothing waits here any more.")
        try await give(desk, "a")
        #expect(desk.sent == nil)
        #expect(desk.failure == "Nothing waits here any more.")
        #expect(desk.stops.map(\.id) == ["a"])
        #expect(wrist.felt == [.failed])
    }

    @Test func sendsWordsWhereTheyBelong() async throws {
        let server = FakeServer([.init(id: "a", kind: "question"), .init(id: "b", kind: "approval")])
        let desk = await desk(server, holdTime: 0.05)
        await desk.say("  Rather blue ", about: try entry(desk, "a"))
        #expect(desk.sent?.title == "To Harbor")
        #expect(desk.sent?.words == "Rather blue")
        await until { desk.sent == nil }
        // Words don't allow a command. They go to who looks after it.
        await desk.say("Why that?", about: try entry(desk, "b"))
        await until { desk.sent == nil }
        await desk.say(" ", to: "thr_pier", called: "Pier")
        await desk.say("Good night", to: "thr_pier", called: "Pier")
        await desk.undo()
        #expect(
            await server.log == [
                "answer a Rather blue", "say Why that? to thr_harbor",
                "say Good night to thr_pier", "unsay qmsg",
            ])
    }

    /// Spoken words would have to be spoken again.
    @Test func keepsWhatWasSaidUntilItIsOut() async throws {
        let server = FakeServer([.init(id: "a", kind: "question")])
        let desk = await desk(server, holdTime: 0.05)
        await server.fail(URLError(.notConnectedToInternet))
        await desk.say("Good night", to: "thr_pier", called: "Pier")
        #expect(desk.sent == nil && desk.failure != nil)
        #expect(desk.unsent?.text == "Good night" && desk.unsent?.name == "Pier")

        // The app may be gone by the time there's a connection.
        await server.fail(nil)
        let next = await self.desk(server, holdTime: 0.05)
        #expect(next.unsent == desk.unsent && next.failure != nil)
        await next.sendAgain()
        await until { next.sent == nil }
        #expect(await server.log == ["say Good night to thr_pier"])
        #expect(next.unsent == nil)
        #expect(await self.desk(server).unsent == nil, "It would go out twice")
    }

    @Test func keepsAnAnswerInOnesOwnWords() async throws {
        let server = FakeServer([.init(id: "a", kind: "question")])
        let desk = await desk(server, holdTime: 0.05)
        await server.fail(URLError(.timedOut))
        await desk.say("Rather blue", about: try entry(desk, "a"))
        #expect(desk.unsent?.text == "Rather blue" && desk.stops.map(\.id) == ["a"])
        await desk.sendAgain()
        #expect(desk.unsent?.text == "Rather blue", "It's lost the second time")
        await server.fail(nil)
        await desk.sendAgain()
        #expect(desk.unsent == nil)
        #expect(await server.log == ["answer a Rather blue"])

        await server.fail(URLError(.timedOut))
        await desk.say("Never mind", to: "thr_pier", called: "Pier")
        // Another message still has its time to be taken back.
        desk.forgetUnsent()
        #expect(await self.desk(server).unsent == nil)
    }

    @Test func tapsTheWristForWhatIsNew() async {
        let server = FakeServer([.init(id: "a", kind: "question")])
        let wrist = Wrist()
        let desk = await desk(server, wrist: wrist)
        #expect(wrist.felt.isEmpty, "What was there before isn't news")
        await server.set([.init(id: "a", kind: "question"), .init(id: "b", kind: "stuck")])
        await desk.refresh()
        #expect(wrist.felt == [.stuck])
        #expect(desk.page == .stop("a"), "Nothing moves while the person reads")
        await server.set([.init(id: "a", kind: "question"), .init(id: "c", kind: "ready")])
        await desk.refresh()
        #expect(wrist.felt == [.stuck, .new])
    }

    @Test func keepsWhatItKnewWithoutTheServer() async throws {
        let server = FakeServer([.init(id: "a", kind: "question")])
        _ = await desk(server)
        await server.fail(URLError(.notConnectedToInternet))
        let next = await desk(server)
        #expect(next.stops.map(\.id) == ["a"])
        #expect(next.problem == .unreachable)
        #expect(next.readAt != nil)

        var asked = 0
        next.onLost = { asked += 1 }
        await server.fail(ServerLink.Failure.needsApp)
        await next.refresh()
        await next.refresh()
        #expect(next.problem == .needsPhone)
        #expect(asked == 1)
        await server.fail(ServerLink.Failure.status(404))
        await next.refresh()
        #expect(next.problem == .noQueue)
    }

    @Test func asksANewServerWhileTheLastStillAnswers() async throws {
        let old = FakeServer([.init(id: "a", kind: "question")])
        let desk = await desk(old)
        await old.wait(.milliseconds(300))
        async let last: Void = desk.refresh()
        try await Task.sleep(for: .milliseconds(50))
        desk.attach(FakeServer([.init(id: "b", kind: "question")]))
        await desk.refresh()
        #expect(desk.stops.map(\.id) == ["b"])
        await last
        #expect(desk.stops.map(\.id) == ["b"], "The last one's answer comes too late")
    }

    @Test func showsWhatComesWhileNothingWaited() async {
        let server = FakeServer([])
        let desk = await desk(server)
        desk.page = .flock
        await server.set([.init(id: "a", kind: "question")])
        await desk.refresh()
        #expect(desk.page == .stop("a"))
    }

    @Test(arguments: [("question", true), ("stuck", true), ("failed", true), ("loose", true), ("ready", false)])
    func doubleTapsOnlyWhatIsHarmless(_ kind: String, _ suits: Bool) async throws {
        let desk = await desk(FakeServer([.init(id: "a", kind: kind)]))
        #expect(try entry(desk, "a").mainChoice?.suitsDoubleTap == suits)
    }

    @Test func drawsWhatItReadLastOnTheFace() async throws {
        let server = FakeServer([.init(id: "a", kind: "question")])
        _ = await desk(server)
        let kept = Kept(folder: folder)
        let entries = WristTimeline.entries(kept, at: .now)
        #expect(entries.map(\.isOld) == [false, true], "After an hour it says how old it is")
        #expect(entries.allSatisfy { $0.water != nil && $0.own != nil && $0.water != $0.own })
        let later = WristTimeline.entries(kept, at: .now + 2 * 60 * 60)
        #expect(later.map(\.isOld) == [true])
        kept.clear()
        #expect(WristTimeline.entries(kept, at: .now)[0].attention == nil)
    }

    @Test func doesWithoutWater() async throws {
        let entry = FakeServer.Entry(id: "a", kind: "question")
        #expect(await desk(FakeServer([entry])).water?.own.keys.sorted() == ["thr_harbor", "thr_lantern"])
        Kept(folder: folder).clear()
        let dry = await desk(FakeServer([entry], hasWork: false))
        #expect(dry.water == nil && dry.stops.map(\.id) == ["a"])
        let entries = WristTimeline.entries(Kept(folder: folder), at: .now)
        #expect(entries[0].attention != nil && entries[0].water == nil)
    }
}
