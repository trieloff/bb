import Foundation
import Testing

@testable import BBVision

private func entry(
    _ id: String, _ kind: Attention.Entry.Kind, waiting: Int = 0, since: Double = 0,
    of coordinator: String? = nil
) -> Attention.Entry {
    var entry = Attention.Entry(
        id: id, kind: kind, threadID: "thread-\(id)", projectID: "p", title: "Thread \(id)",
        since: Date(timeIntervalSince1970: since), text: "Text of \(id)")
    entry.waiting = waiting
    entry.coordinator = coordinator.map { .init(threadID: $0, title: "Harbor Coordinator") }
    return entry
}

struct AttentionTests {
    @Test func saysHowEachThreadLooks() throws {
        func queue(_ covers: String) throws -> Attention.Entry {
            let answer = """
                {"entries":[
                  {"id":"a","kind":"ready","threadId":"thr_a","projectId":"p","projectName":"Garden",
                   "title":"Beds","coordinator":{"threadId":"thr_c","title":"Garden Coordinator"},
                   "since":1000,"text":"Dig","options":[],"multiSelect":false,"allowsText":true,
                   "waiting":0,"source":{"type":"thread"}}],\(covers)
                 "held":[],"coordinators":{"total":1,"working":0},"generatedAt":2000}
                """
            return try #require(try JSONDecoder().decode(Attention.self, from: Data(answer.utf8)).entries.first)
        }
        let known = try queue(
            #""covers":[{"threadId":"thr_a","hue":200,"picture":null},{"threadId":"thr_c","hue":40,"picture":"ab12"}],"#)
        #expect(known.asker == ThreadLook(threadID: "thr_a", hue: 200))
        // The card has the coordinator's name, so it has its picture, too.
        #expect(known.shown == ThreadLook(threadID: "thr_c", hue: 40, picture: "ab12"))
        // Without a date it's one of the first three textures, as in the app.
        #expect(known.shown.drawing.texture == .print)
        let new = try queue(#""covers":[{"threadId":"thr_c","hue":40,"picture":null,"createdAt":1798675200000}],"#)
        #expect(new.shown.drawing.texture == .wash)
        let onLockScreen = FlockState.Thing.Cover(new.shown)?.look(of: "thr_c")
        #expect(onLockScreen == new.shown)
        let written = try queue(
            #""covers":[{"threadId":"thr_c","hue":40,"picture":null,"createdAt":1000,"languages":[{"name":"go","share":0.5},{"name":"sql","share":0.5},{"name":"cobol","share":0.1}]}],"#)
        #expect(written.shown.drawing.parts.map(\.tenths) == [5, 5])
        #expect(FlockState.Thing.Cover(written.shown)?.look(of: "thr_c") == written.shown)
        // An older server doesn't say it, and then it's the colour of the project's name.
        let older = try queue("")
        #expect(older.shown == ThreadLook(threadID: "thr_c", name: "Garden", isAlone: true))
        #expect(older.asker.hue == ThreadLook.hue(ThreadLook.hue(of: "Garden"), within: "thr_a"))
    }

    /// What's for the watch or the car goes with the iPhone. An iPhone Duo is one, too.
    @Test(arguments: [
        (.iphone, ["any", "iphone", "watch", "car", "several"]), (.ipad, ["any", "ipad", "several"]),
        (.mac, ["any", "mac"]), (.vision, ["any", "vision"]), (.watch, ["any", "watch"]), (.car, ["any", "car"]),
    ] as [(Device, [String])])
    func showsWhatIsForTheDevice(device: Device, shown: [String]) {
        var all = Attention()
        let kinds: [(String, [Device])] =
            [("any", []), ("several", [.iphone, .ipad]), ("new", [.other])]
            + Device.allCases.filter { $0 != .other }.map { ($0.rawValue, [$0]) }
        all.entries = kinds.map { id, devices in
            var one = entry(id, .loose)
            one.devices = devices
            return one
        }
        all.later = all.entries.map { .init(entry: $0, until: .now) }
        let own = all.meant(for: device)
        #expect(Set(own.entries.map(\.id)) == Set(shown))
        #expect(own.elsewhere.count == kinds.count - shown.count)
        #expect(own.later?.count == shown.count)
        // All numbers are of the same list: the card, the Live Activity and the summary.
        #expect(own.stops.flatMap(\.entries).count == shown.count)
        #expect(FlockState(own, at: .now).card?.things ?? 1 == shown.count)
        // The car has it from the iPhone.
        #expect(own.meant(for: .car).entries.count == all.meant(for: .car).entries.count)
    }

    /// The plugin that sends to closed apps reads the same sample, and counts as many.
    @Test func countsWhatTheServerPushes() throws {
        struct Sample: Decodable {
            let queue: Attention
            let shown: [String: [String]]
        }
        let file = AppFiles.folder.appending(path: "push/samples/by-device.json")
        let sample = try JSONDecoder().decode(Sample.self, from: Data(contentsOf: file))
        #expect(sample.shown.count == 4 && sample.shown["mac"]?.count == 2)
        for (name, shown) in sample.shown {
            let own = sample.queue.meant(for: try #require(Device(rawValue: name)))
            #expect(own.entries.map(\.id) == shown, "\(name)")
            #expect(own.elsewhere.count == 3 - shown.count, "\(name)")
            #expect(FlockState(own, at: .now).card?.things ?? 1 == shown.count, "\(name)")
        }
    }

    @Test func readsWhatADeviceIsFor() throws {
        func thing(_ id: String, _ devices: String) -> String {
            """
            {"id":"\(id)","kind":"loose","threadId":"t","projectId":"p","title":"T","since":1000,"text":"\(id)",
             "options":[],"multiSelect":false,"allowsText":false,"waiting":0,"source":{"type":"card","itemId":"\(id)"}\(devices)}
            """
        }
        let things = [thing("a", ""), thing("b", #","devices":[]"#), thing("c", #","devices":["ring"]"#)]
        let answer = #"{"entries":[\#(things.joined(separator: ","))],"held":[],"coordinators":{"total":1,"working":0}}"#
        let attention = try JSONDecoder().decode(Attention.self, from: Data(answer.utf8))
        #expect(attention.entries.map(\.id) == ["a", "b"])
        #expect(attention.elsewhere.map(\.id) == ["c"] && attention.elsewhere[0].devices == [.other])
        // One that's ticked off there leaves, and comes back to where it was.
        let without = attention.settling(["c"])
        #expect(without.elsewhere.isEmpty)
        #expect(without.bringingBack(attention.elsewhere[0]) == attention)
    }

    @Test func readsTheQueueAndSkipsWhatItDoesNotKnow() throws {
        let answer = """
            {"entries":[
              {"id":"a","kind":"question","threadId":"t","projectId":"p","projectName":null,
               "title":"Harbor Coordinator","coordinator":{"threadId":"t","title":"Harbor Coordinator"},
               "since":1000,"text":"Which teal?","short":null,"detail":null,
               "options":[{"value":"teal","label":"Teal #12A594","description":null,"image":null}],
               "recommended":"teal","multiSelect":false,"allowsText":true,"waiting":3,
               "questions":null,"source":{"type":"card","itemId":"i"}},
              {"id":"b","kind":"telepathy"}],
             "held":[{"answerId":"h","entryId":"x","threadId":"t","label":"Pine","sendsAt":6000}],
             "coordinators":{"total":45,"working":9},"pulls":null,"issues":140,
             "mergedLastHour":3,"generatedAt":2000}
            """
        let attention = try JSONDecoder().decode(Attention.self, from: Data(answer.utf8))
        let first = try #require(attention.entries.first)
        #expect(attention.entries.count == 1)
        #expect(first.name == "Harbor" && first.source == .card(itemID: "i"))
        #expect(first.since == Date(timeIntervalSince1970: 1))
        #expect(attention.held.first?.sendsAt == Date(timeIntervalSince1970: 6))
        #expect(attention.calm == "9 at work, 3 merged")
    }

    @Test func knowsWhatWasPutOffAndWhetherThatCanBe() throws {
        func read(_ later: String) throws -> Attention {
            let answer = #"{"entries":[],\#(later)"held":[],"coordinators":{"total":1,"working":0}}"#
            return try JSONDecoder().decode(Attention.self, from: Data(answer.utf8))
        }
        let thing = """
            {"id":"a","kind":"loose","threadId":"t","projectId":"p","title":"Harbor","since":1000,
             "text":"Look at the labels","options":[],"multiSelect":false,"allowsText":false,
             "waiting":0,"source":{"type":"card","itemId":"i"},"until":9000}
            """
        let putOff = try #require(try read(#""later":[\#(thing)],"#).later?.first)
        #expect(putOff.until == Date(timeIntervalSince1970: 9) && putOff.entry.isOnCard)
        #expect(try read(#""later":[],"#).later == [])
        #expect(try read("").later == nil)
    }

    @Test func leavesOutOfACardWhatWasPutOff() throws {
        let later = (Date.now.timeIntervalSince1970 + 60) * 1000
        let items = [("a", ""), ("b", #","laterUntil":\#(later)"#), ("c", #","laterUntil":1000"#)]
            .map { #"{"id":"\#($0)","kind":"loose","text":"T","state":"open"\#($1)}"# }
            .joined(separator: ",")
        let notes = #"{"decisionCard":{"postedAt":0,"summary":"S","items":[\#(items)]}}"#
        let thread = ThreadReference(profileID: "s", threadID: "t", projectID: "p")
        let card = try DecisionInbox.Card(notes: Data(notes.utf8), of: thread, title: "T")
        #expect(card?.items.map(\.id) == ["a", "c"])
    }

    @Test func putsWhatStandsStillFirstAndSmallThingsTogether() {
        let attention = Attention(entries: [
            entry("loose-1", .loose, since: 1), entry("ready", .ready), entry("late", .question, since: 9),
            entry("early", .approval, since: 2), entry("many", .question, waiting: 3, since: 9),
            entry("loose-2", .loose, since: 0), entry("stuck", .stuck, since: 99),
        ])
        #expect(attention.stops.map(\.id) == ["stuck", "many", "early", "late", "ready", "loose"])
        #expect(attention.stops.last?.entries.map(\.id) == ["loose-2", "loose-1"])
    }

    @Test func bringsOneCoordinatorsThingsToTheFrontAndKeepsTheOthers() {
        let attention = Attention(entries: [
            entry("stuck", .stuck), entry("mine", .question, of: "harbor"),
            entry("loose-1", .loose), entry("loose-2", .loose, since: 5, of: "harbor"),
        ])
        let stops = attention.stops(first: "harbor")
        #expect(stops.map(\.id) == ["mine", "loose", "stuck"])
        #expect(stops[1].entries.map(\.id) == ["loose-2", "loose-1"])
        #expect(attention.stops(first: "nobody") == attention.stops)
    }

    @Test func goesOnToTheNextOfThoseThatWaited() {
        let stops = Attention.stops([entry("c", .question, since: 3), entry("d", .question, since: 4)])
        #expect(Attention.successor(of: "b", in: stops, before: ["a", "b", "c", "d"]) == "c")
        #expect(Attention.successor(of: "d", in: stops, before: ["a", "b", "c", "d"]) == "d")
        #expect(Attention.successor(of: "e", in: stops, before: ["c", "d", "e"]) == "c")
        #expect(Attention.successor(of: "c", in: [], before: ["c"]) == nil)
    }

    @Test func fillsOnlyWhatIsSuggested() throws {
        var question = entry("q", .question, of: "harbor")
        question.options = [
            .init(value: "lagoon", label: "Lagoon #1FA2C9"), .init(value: "teal", label: "Teal"),
        ]
        #expect(question.mainChoice == nil)
        question.recommended = "teal"
        #expect(question.mainChoice?.id == "teal")
        #expect(question.choices.first?.swatch == "#1FA2C9")

        var approval = entry("a", .approval)
        approval.options = [.init(value: "allow", label: "Allow"), .init(value: "deny", label: "Deny")]
        #expect(approval.choices.map(\.id) == ["allow", "deny"], "Only what the agent accepts")
        #expect(approval.mainChoice == nil, "An agent that asks first suggests nothing")
        approval.isAnswerable = false
        #expect(approval.choices.map(\.effect) == [.openThread])
    }

    @Test func writesAnswersAsTheServerReadsThem() throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let answer = entry("q", .question).pick(["teal"], text: "A bit darker")
        #expect(
            String(decoding: try encoder.encode(answer), as: UTF8.self)
                == #"{"action":"answer","entryId":"q","holdSeconds":5,"text":"A bit darker","values":["teal"]}"#)
        let resume = entry("s", .stuck).act(.resume)
        #expect(
            String(decoding: try encoder.encode(resume), as: UTF8.self)
                == #"{"action":"continue","entryId":"s","holdSeconds":5}"#)
        let later = entry("l", .loose).putOff(until: Date(timeIntervalSince1970: 9))
        #expect(
            String(decoding: try encoder.encode(later), as: UTF8.self)
                == #"{"action":"later","entryId":"l","holdSeconds":5,"until":9000}"#)
    }

    @Test func countsLooseEndsBesideTheirName() {
        let loose = Attention.Stop.loose([entry("a", .loose), entry("b", .loose)])
        #expect(loose.name == "For you" && loose.label == "For you 2" && loose.headline == "For you 2")
        #expect(loose.title == nil)
        #expect(Word.parts(questions: 2, steps: 1, loose: 3) == ["2 questions", "1 next step", "For you 3"])
    }

    @Test func saysWhoWaitsAndForHowLong() {
        let now = Date(timeIntervalSince1970: 48 * 60)
        var question = entry("q", .question, waiting: 3, of: "harbor")
        #expect(question.headline == "Harbor asks")
        #expect(question.standing(at: now) == "3 waiting, 48 min")
        #expect(question.spokenStanding(at: now) == "3 waiting for 48 min")
        question.waiting = 0
        #expect(question.standing(at: now) == "Thread q, 48 min")
        #expect(question.spokenStanding(at: now) == "Thread q, for 48 min")
        #expect(entry("s", .stuck).brief(at: now) == "48 min")
        // That's over.
        let failed = entry("f", .failed)
        #expect(failed.standing(at: now) == failed.since.when(from: now))
    }
}

struct TimeTests {
    /// A Wednesday at 17:03 in Berlin.
    private let now = Date(timeIntervalSince1970: 1_801_065_780)
    private let day = 86_400.0

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin") ?? .gmt
        return calendar
    }

    private func when(
        _ days: Double, _ place: Date.Place = .row, hasClock: Bool = true, for locale: String = "en_GB"
    ) -> String {
        (now + days * day)
            .when(from: now, in: place, hasClock: hasClock, calendar: calendar, for: Locale(identifier: locale))
    }

    @Test func saysHowLongInItsLargestUnit() {
        let english = Locale(identifier: "en_GB")
        for (minutes, words) in [
            (0, "1 min"), (48, "48 min"), (60, "1 h"), (119, "1 h"), (3 * 60, "3 h"), (24 * 60, "1 day"),
            (50 * 60, "2 days"),
        ] {
            #expect((now - Double(minutes) * 60).howLong(until: now, for: english) == words)
        }
        #expect((now - 2 * day).howLong(until: now, for: Locale(identifier: "de_DE")) == "2 Tage")
    }

    @Test func saysWhenItWasAndWillBe() {
        #expect(when(0) == "17:03")
        #expect(when(-1) == "Yesterday" && when(-1, .sentence) == "yesterday")
        #expect(when(-3) == "Sun" && when(-3, .heading) == "Sunday")
        #expect(when(1) == "Tomorrow 17:03" && when(1, hasClock: false) == "Tomorrow")
        #expect(when(3, .sentence) == "Sat 17:03")
        #expect(when(0, .heading) == "Today" && when(1, .heading) == "Tomorrow")
        #expect(when(-20).hasSuffix("Jan") && when(-400).contains("202"))
    }

    @Test func followsTheClockAndTheLanguageOfTheDevice() {
        #expect(when(0, for: "en_US").contains("5:03"))
        #expect(when(-1, for: "de_DE") == "Gestern")
    }
}

struct PaceTests {
    @Test func saysHowLongThingsTook() {
        #expect(Pace(id: "p", hours: [5, 28.8 * 2, nil]).caption == "Closed after \((2.4).formatted()) days")
        #expect(Pace(id: "p", hours: [0.5]).caption == "Closed after 30 min")
        #expect(Pace(id: "p", hours: [nil, nil]).caption == nil)
    }

    @Test func givesEachCoordinatorItsMostUrgentSign() {
        let attention = Attention(entries: [
            entry("loose", .loose, of: "harbor"), entry("ask", .question, of: "harbor"),
            entry("stuck", .stuck, of: "orchard"),
        ])
        let lines = ["quiet", "harbor", "busy", "orchard"].map { (id: $0, hours: [Double?]([1, 2])) }
        let paces = attention.paces(lines, working: ["busy", "harbor"])
        #expect(paces.map(\.id) == ["orchard", "harbor", "quiet", "busy"])
        #expect(paces.map(\.state) == [.waiting(.stuck), .waiting(.question), .resting, .working])
    }
}

@MainActor
struct AttentionDeskTests {
    @MainActor
    private final class Server {
        var asked: [String] = []
        var refusal: String?
        /// Has its answers wait on their way.
        var isHeld = false
        /// What it refuses, and what doesn't get to it.
        var refused: Set<String> = []
        var lost: Set<String> = []

        func send(_ request: ThreadBoard.Request) async throws -> Data {
            let method = request.path.split(separator: "/").last.map(String.init) ?? ""
            asked.append(method)
            _ = await soon { !isHeld }
            if lost.contains(method) { throw URLError(.notConnectedToInternet) }
            if refused.contains(method) { return Data(#"{"result":{"ok":false,"reason":"It's out."}}"#.utf8) }
            if let refusal { return Data(#"{"result":{"ok":false,"reason":"\#(refusal)"}}"#.utf8) }
            return Data(#"{"result":{"ok":true,"answerId":"h1","sendsAt":1}}"#.utf8)
        }
    }

    private let server = Server()
    private let desk = AttentionDesk()
    private let question = entry("q", .question)

    init() {
        let server = server
        // No test takes as long, so an answer only goes out by itself where one wants it to.
        desk.holdTime = .seconds(600)
        desk.attach { try await server.send($0) }
        desk.receive(Attention(entries: [question, entry("r", .ready)]), asOf: .now)
    }

    @Test func takesAnAnswerBack() async {
        #expect(await desk.answer(question.pick(["teal"]), saying: "Teal sent"))
        #expect(desk.attention?.entries.map(\.id) == ["r"])
        #expect(desk.undoable?.text == "Teal sent")
        await desk.undo()
        #expect(server.asked == ["answerQueue", "undoAnswer"])
        #expect(desk.attention?.entries.map(\.id) == ["q", "r"])
        #expect(desk.undoable == nil && desk.failure == nil)
    }

    /// The server leaves out what was answered from then on.
    @Test func bringsBackWhatAReadHasLeftOutMeanwhile() async {
        await desk.answer(question.pick(["teal"]), saying: "Teal sent")
        desk.receive(Attention(entries: [entry("r", .ready)]), asOf: .now)
        await desk.undo()
        #expect(desk.attention?.entries.map(\.id) == ["q", "r"])
    }

    @Test func takesAnAnswerBackThatIsStillOnItsWay() async throws {
        server.isHeld = true
        let answer = Task { await desk.answer(question.pick(["teal"]), saying: "Teal sent") }
        #expect(await soon { desk.undoable != nil && server.asked == ["answerQueue"] })
        await desk.undo()
        server.isHeld = false
        #expect(await !answer.value)
        #expect(server.asked == ["answerQueue", "undoAnswer"])
        #expect(desk.attention?.entries.map(\.id) == ["q", "r"])
    }

    @Test func showsTheQuestionAgainWhenTheServerRefuses() async {
        server.refusal = "Someone else answered."
        #expect(await !desk.answer(question.pick(["teal"]), saying: "Teal sent"))
        #expect(desk.attention?.entries.map(\.id) == ["q", "r"])
        #expect(desk.failure?.reason == "Someone else answered." && desk.undoable == nil)
    }

    private func loose(_ id: String) -> Attention.Entry {
        var entry = entry(id, .loose)
        entry.source = .card(itemID: id)
        return entry
    }

    /// The card itself has it as open until the server has let go of the answer.
    @Test func remembersTicksUntilTheyWaitAgain() async {
        let (one, two) = (loose("l1"), loose("l2"))
        desk.receive(Attention(entries: [one, two]), asOf: .now)
        await desk.answer(one.act(.done), saying: "Done")
        await desk.answer(two.act(.done), saying: "Done")
        #expect(desk.ticks.map(\.id) == ["l1", "l2"], "The second one didn't count")
        desk.receive(Attention(), asOf: .now)
        #expect(desk.ticks.count == 2)

        server.refusal = "The card is gone."
        desk.receive(Attention(entries: [loose("l3")]), asOf: .now)
        await desk.answer(loose("l3").act(.done), saying: "Done")
        #expect(desk.ticks.map(\.id) == ["l1", "l2"] && desk.failure?.reason == "The card is gone.")
        desk.receive(Attention(entries: [one]), asOf: .now)
        #expect(desk.ticks.map(\.id) == ["l2"])
    }

    @Test func takesTheFirstOfTwoTicksOffWhileTheServerHoldsIt() async {
        let (one, two) = (loose("l1"), loose("l2"))
        desk.receive(Attention(entries: [one, two]), asOf: .now)
        await desk.answer(one.act(.done), saying: "Done")
        await desk.answer(two.act(.done), saying: "Done")
        #expect(await desk.takeOff(one) == .off)
        #expect(server.asked == ["answerQueue", "answerQueue", "undoAnswer"])
        #expect(desk.ticks.map(\.id) == ["l2"] && desk.attention?.entries.map(\.id) == ["l1"])
        #expect(await desk.takeOff(one) == .isOut, "It isn't held any more")
    }

    /// Two ticks, both still on their way.
    private func tickTwo() async -> (Attention.Entry, Task<Void, Never>) {
        let (one, two) = (loose("l1"), loose("l2"))
        desk.receive(Attention(entries: [one, two]), asOf: .now)
        server.isHeld = true
        let first = Task { _ = await desk.answer(one.act(.done), saying: "Done") }
        #expect(await soon { server.asked.count == 1 })
        let second = Task { _ = await desk.answer(two.act(.done), saying: "Done") }
        #expect(await soon { server.asked.count == 2 })
        return (one, Task { _ = await (first.value, second.value) })
    }

    @Test func takesATickOffThatIsStillOnItsWayOnceTheServerHasIt() async {
        let (one, both) = await tickTwo()
        let off = Task { await desk.takeOff(one) }
        #expect(await soon { desk.ticks.map(\.id) == ["l2"] }, "It's off at once")
        try? await Task.sleep(for: .milliseconds(100))
        #expect(server.asked == ["answerQueue", "answerQueue"], "It doesn't know yet what to take back")
        server.isHeld = false
        #expect(await off.value == .off)
        await both.value
        #expect(server.asked == ["answerQueue", "answerQueue", "undoAnswer"])
        #expect(desk.ticks.map(\.id) == ["l2"] && desk.attention?.entries.map(\.id) == ["l1"])
        #expect(desk.undoable?.entryID == "l2" && desk.failure == nil)
    }

    @Test func goesByTheLastTapOnATickThatIsStillOnItsWay() async {
        let (one, both) = await tickTwo()
        let off = Task { await desk.takeOff(one) }
        #expect(await soon { desk.ticks.map(\.id) == ["l2"] })
        #expect(desk.tickAgain("l1", on: one.threadID) && desk.ticks.count == 2)
        server.isHeld = false
        #expect(await off.value == .stands)
        await both.value
        #expect(server.asked == ["answerQueue", "answerQueue"] && desk.ticks.count == 2)
    }

    /// The last one is taken back by its own way, which the next tick has to wait for.
    @Test func ticksAgainWhatIsStillBeingTakenBack() async {
        let one = loose("l1")
        desk.receive(Attention(entries: [one]), asOf: .now)
        await desk.answer(one.act(.done), saying: "Done")
        server.isHeld = true
        let back = Task { await desk.undo() }
        #expect(await soon { desk.ticks.isEmpty && server.asked.count == 2 })
        #expect(desk.tickAgain("l1", on: one.threadID) && desk.ticks.map(\.id) == ["l1"])
        server.isHeld = false
        await back.value
        #expect(server.asked == ["answerQueue", "undoAnswer", "answerQueue"])
        #expect(desk.ticks.map(\.id) == ["l1"] && desk.attention?.entries.isEmpty == true && desk.failure == nil)

        server.isHeld = true
        let again = Task { await desk.undo() }
        #expect(await soon { server.asked.count == 4 })
        #expect(desk.tickAgain("l1", on: one.threadID))
        #expect(await desk.takeOff(one) == .stands && desk.ticks.isEmpty)
        server.isHeld = false
        await again.value
        #expect(server.asked.last == "undoAnswer" && desk.attention?.entries.map(\.id) == ["l1"])
    }

    /// Only then is it time to do it the other way round.
    @Test func saysThatATickIsOutOnlyIfTheServerSaysSo() async {
        let (one, both) = await tickTwo()
        server.refused = ["undoAnswer"]
        let off = Task { await desk.takeOff(one) }
        server.isHeld = false
        #expect(await off.value == .isOut)
        await both.value
        #expect(desk.ticks.contains { $0.id == "l1" }, "It's done until the server has reopened it")
        #expect(desk.failure == nil)
    }

    @Test func putsATickBackThatCouldNotBeTakenOff() async {
        let (one, two) = (loose("l1"), loose("l2"))
        desk.receive(Attention(entries: [one, two]), asOf: .now)
        await desk.answer(one.act(.done), saying: "Done")
        await desk.answer(two.act(.done), saying: "Done")
        server.lost = ["undoAnswer"]
        #expect(await desk.takeOff(one) == .stands)
        #expect(Set(desk.ticks.map(\.id)) == ["l1", "l2"] && desk.failure?.entryID == "l1")
        await desk.undo()
        #expect(Set(desk.ticks.map(\.id)) == ["l1", "l2"] && desk.failure?.entryID == "l2")
        // Both can still be taken off once the server is there.
        server.lost = []
        #expect(await desk.takeOff(one) == .off)
        #expect(await desk.takeOff(two) == .off)
        #expect(desk.ticks.isEmpty && desk.failure == nil)
    }

    /// An older server holds nothing, so it's out as soon as it got there.
    @Test func waitsForAnOlderServerToHaveTheTick() async {
        let (one, two) = (loose("l1"), loose("l2"))
        desk.receive(Attention(entries: [one, two]), asOf: .now)
        let request = ThreadBoard.Request(method: "POST", path: "old/actOnCard")
        await desk.answer(one.act(.done), saying: "Done", without: request)
        server.isHeld = true
        let second = Task { await desk.answer(two.act(.done), saying: "Done", without: request) }
        #expect(await soon { server.asked == ["actOnCard"] })
        // The second one has to wait for it, and nobody has heard of that one.
        let offs = Task { await desk.takeOff(one) }
        let other = Task { await desk.takeOff(two) }
        #expect(await soon { desk.ticks.isEmpty })
        server.isHeld = false
        #expect(await offs.value == .isOut)
        #expect(await other.value == .off)
        #expect(await !second.value)
        #expect(server.asked == ["actOnCard"] && desk.ticks.map(\.id) == ["l1"])
    }

    /// What was read before the answer arrived still has the question.
    @Test func keepsAnAnsweredQuestionAwayFromAnOlderRead() async {
        let before = ContinuousClock.now
        await desk.answer(question.pick(["teal"]), saying: "Teal sent")
        desk.receive(Attention(entries: [question]), asOf: before)
        #expect(desk.attention?.entries.isEmpty == true)
        desk.receive(Attention(entries: [question]), asOf: .now)
        #expect(desk.attention?.entries.map(\.id) == ["q"], "It still waits, so it's shown")
    }

    /// Also while the last answer still goes out.
    @Test func answersOnceHoweverOftenItsPressed() async {
        let request = ThreadBoard.Request(method: "POST", path: "old/actOnCard")
        await desk.answer(entry("r", .ready).act(.done), saying: "Done", without: request)
        server.isHeld = true
        let first = Task { await desk.answer(question.pick(["teal"]), saying: "Teal sent") }
        #expect(await soon { server.asked == ["actOnCard"] })
        #expect(await !desk.answer(question.pick(["teal"]), saying: "Teal sent"))
        server.isHeld = false
        #expect(await first.value)
        #expect(server.asked == ["actOnCard", "answerQueue"])
    }

    @Test func sendsWhatItHeldOnceTheTimeIsOver() async {
        desk.holdTime = .milliseconds(20)
        let request = ThreadBoard.Request(method: "POST", path: "old/actOnCard")
        await desk.answer(question.pick(["teal"]), saying: "Teal sent", without: request)
        #expect(await soon { desk.undoable == nil && server.asked == ["actOnCard"] })
        #expect(desk.failure == nil && desk.attention?.entries.map(\.id) == ["r"])
    }

    @Test func holdsAnAnswerItselfForAnOlderServer() async {
        let request = ThreadBoard.Request(method: "POST", path: "old/actOnCard")
        await desk.answer(question.pick(["teal"]), saying: "Teal sent", without: request)
        #expect(server.asked.isEmpty)
        await desk.undo()
        #expect(server.asked.isEmpty && desk.attention?.entries.count == 2)

        await desk.answer(question.pick(["teal"]), saying: "Teal sent", without: request)
        await desk.answer(entry("r", .ready).act(.run), saying: "Starts", without: request)
        #expect(server.asked == ["actOnCard"], "The one before can't be taken back anymore")
        #expect(desk.undoable?.entryID == "r")
        await desk.release()
        #expect(server.asked.count == 2 && desk.undoable == nil)
        #expect(desk.attention?.entries.isEmpty == true)
    }
}

struct AttentionFallbackTests {
    private let threads = [
        ThreadSummary(
            id: "harbor", projectID: "p", projectName: "P", title: "Harbor", state: .idle,
            isUnread: false, isPinned: false, updatedAt: .now),
        ThreadSummary(
            id: "worker", projectID: "p", projectName: "P", title: "Cart", state: .running,
            isUnread: false, isPinned: false, updatedAt: .now, parentID: "harbor"),
        ThreadSummary(
            id: "alone", projectID: "p", projectName: "P", title: "Alone", state: .needsYou,
            isUnread: false, isPinned: false, updatedAt: .now),
    ]

    @Test func countsWhatsOpenAndWhosAtWork() {
        var decisions = Decisions()
        decisions.coordinators["harbor"] = Coordinator(
            id: "harbor", headline: nil, openQuestions: 0, openThreads: 1)
        var attention = Attention()
        attention.issues = 140
        attention.pulls = .init(open: 1, draft: 2, failing: 0)
        // The coordinator rests, but its worker doesn't.
        let status = StatusCounts(attention: attention, decisions: decisions, threads: threads)
        #expect(
            status.counts.map(\.spoken) == [
                "140 open issues", "1 open pull request", "1 coordinator at work", "1 worker at work",
            ])
        // Without the plugin only the threads are known.
        let bare = StatusCounts(attention: nil, decisions: nil, threads: threads)
        #expect(bare.counts.map(\.spoken) == ["1 worker at work"])
    }

    @Test func readsTheOlderListsAsOneQueue() throws {
        let inbox = try JSONDecoder().decode(
            DecisionInbox.self,
            from: Data(
                """
                {"cards":[{"threadId":"worker","projectId":"p","title":"Cart","at":1,"summary":"S","items":[
                  {"id":"a","kind":"question","text":"Which?","options":["Teal","Pine"],"recommended":"Pine","state":"open"},
                  {"id":"b","kind":"next","text":"Merge it","state":"open"},
                  {"id":"c","kind":"loose","text":"Try it","state":"done"}]}],
                 "questions":[{"threadId":"alone","projectId":"p","title":"Alone","at":2,"interactionId":"i",
                  "via":"resolve","questions":[{"id":"x","prompt":"When?","multiSelect":false,"allowFreeText":true,
                   "options":[{"value":"0","label":"Now (Recommended)","description":null}]}]}],
                 "stalled":[{"threadId":"worker","projectId":"p","title":"Cart","at":3,"excerpt":""}]}
                """.utf8))
        var decisions = Decisions()
        decisions.coordinators["harbor"] = Coordinator(
            id: "harbor", headline: nil, openQuestions: 1, openThreads: 1)
        let attention = Attention(inbox: inbox, decisions: decisions, threads: threads)
        #expect(attention.stops.map(\.kind) == [.stuck, .question, .question, .ready])
        #expect(attention.stops.map(\.name) == ["Harbor", "Harbor", "Alone", "Harbor"])
        #expect(attention.coordinators == .init(total: 1, working: 1))
        let asked = attention.stops[2].entries[0]
        #expect(asked.options.first?.label == "Now" && asked.recommended == "0")

        let card = attention.stops[1].entries[0]
        let answer = try #require(
            ThreadBoard.request(for: card.pick(["Pine"]), to: card, in: inbox)?.body)
        #expect(
            String(decoding: answer, as: UTF8.self)
                == #"{"action":"answer","answer":"Pine","itemId":"a","threadId":"worker"}"#)
        let reply = try #require(
            ThreadBoard.request(for: asked.pick(["0"]), to: asked, in: inbox)?.body)
        #expect(String(decoding: reply, as: UTF8.self).contains(#""x":{"selected":["0"]}"#))

        // "Hand back" would have the agent start on what was turned down.
        let step = attention.stops[3].entries[0]
        let dismissal = try #require(
            ThreadBoard.request(for: step.act(.handBack), to: step, in: inbox)?.body)
        #expect(String(decoding: dismissal, as: UTF8.self).contains(#""action":"notNow""#))
    }

    @Test func leadsToTheThreadWithoutThePlugin() {
        let attention = Attention(inbox: nil, decisions: nil, threads: threads)
        #expect(attention.entries.map(\.threadID) == ["alone"])
        #expect(attention.entries.first?.choices.map(\.effect) == [.openThread])
    }
}

@MainActor
struct AppPlacesTests {
    private let thread = ThreadReference(profileID: "s", threadID: "harbor", projectID: "p")

    @Test func goesFromAThreadToItsDecisionsAndBack() {
        let places = AppPlaces()
        places.choose(.work)
        places.open(thread)
        places.showInbox(first: thread, entry: "teal")
        #expect(places.tab == .inbox && places.inboxFirst == thread && places.thread == nil)
        places.goBack()
        #expect(places.tab == .work && places.thread == thread && places.inboxFirst == nil)
    }

    @Test func goesBackToTheListWhenItsTabIsChosenAgain() {
        let places = AppPlaces()
        places.choose(.work)
        places.open(thread)
        places.choose(.projects)
        places.choose(.work)
        #expect(places.thread == thread)
        places.choose(.work)
        #expect(places.thread == nil)
    }
}
