import Foundation
import Testing

@testable import BBVision

/// The queue and the coordinators as the server sends them.
struct OneCardStage {
    static let now = Calendar.current.date(
        from: DateComponents(year: 2026, month: 5, day: 20, hour: 14, minute: 32))!

    var entries: [String] = []
    var held: [String] = []
    var memory = OneCardMemory()

    static func at(_ minutes: Double) -> Date { now + minutes * 60 }
    private static func milliseconds(_ date: Date) -> Int { Int(date.timeIntervalSince1970 * 1000) }

    static func entry(
        _ id: String, _ kind: String, of name: String = "Harbor", text: String = "Which teal?",
        short: String? = nil, detail: String? = nil, options: [String] = [],
        recommended: String? = nil, waiting: Int = 0, minutes: Double = -3, more: String = ""
    ) -> String {
        func quoted(_ text: String?) -> String {
            text.map { String(decoding: try! JSONEncoder().encode($0), as: UTF8.self) } ?? "null"
        }
        let options = options.map { #"{"value":\#(quoted($0)),"label":\#(quoted($0))}"# }
        let thread = name.lowercased()
        return """
            {"id":"\(id)","kind":"\(kind)","threadId":"\(thread)","projectId":"p",
             "title":"\(name) Coordinator",
             "coordinator":{"threadId":"\(thread)","title":"\(name) Coordinator"},
             "since":\(milliseconds(at(minutes))),"text":\(quoted(text)),"short":\(quoted(short)),
             "detail":\(quoted(detail)),"options":[\(options.joined(separator: ","))],
             "recommended":\(quoted(recommended)),"multiSelect":false,"allowsText":true,
             "waiting":\(waiting),"source":{"type":"card","itemId":"i"}\(more)}
            """
    }

    static func answer(_ id: String, to entry: String, of name: String, seconds: Double) -> String {
        """
        {"answerId":"\(id)","entryId":"\(entry)","threadId":"\(name.lowercased())",
         "label":"Pine","sendsAt":\(milliseconds(now + seconds))}
        """
    }

    var queue: Data {
        Data(
            """
            {"result":{"entries":[\(entries.joined(separator: ","))],
             "held":[\(held.joined(separator: ","))],
             "coordinators":{"total":45,"working":9}}}
            """.utf8)
    }

    static let names = ["Harbor", "Lantern", "Orchard", "Cedar", "Fern", "Quill", "Falcon", "Tide"]
    static var flock: Data {
        let rows = names.enumerated().map { place, name in
            let hours = (0..<14).map { day -> String in
                if (day * 7 + place * 5) % 11 == 0 { return "null" }
                return "\(Double((day * 5 + place * 3) % 9 + 2) * [1.2, 0.3, 4, 0.1][place % 4])"
            }
            return """
                {"threadId":"\(name.lowercased())","title":"\(name) Coordinator",
                 "headline":"Dark mode is in review","metrics":{"mttr":[\(hours.joined(separator: ","))]}}
                """
        }
        return Data(#"{"result":{"coordinators":[\#(rows.joined(separator: ","))]}}"#.utf8)
    }

    /// Two weeks of each one's work. An older plugin says nothing of it.
    static var work: Data {
        let groups = names.indices.map { place in
            let issues = (0..<30).map { index in
                let time = [40, 900, 200, -1, 3000, 90, 7000][(index * 5 + place) % 7]
                return "\((index * 37 + place * 11) % 60 * 20 + 80),\(time)"
            }
            return #"{"issues":[\#(issues.joined(separator: ","))],"pulls":[],"dropped":[],"threads":[]}"#
        }
        let coordinators = names.enumerated().map {
            #"{"threadId":"\#($0.element.lowercased())","groups":[\#($0.offset)]}"#
        }
        return Data(
            """
            {"result":{"key":"k","readAt":0,"work":{"start":\(milliseconds(at(-14 * 24 * 60))),
             "groups":[\(groups.joined(separator: ","))],
             "coordinators":[\(coordinators.joined(separator: ","))]}}}
            """.utf8)
    }

    /// Read at this many minutes from now.
    func read(_ minutes: Double = 0, hasWork: Bool = true) -> OneCardMemory {
        var memory = memory
        memory.receive(queue, at: Self.at(minutes))
        memory.flock = Self.flock
        memory.flockReadAt = Self.at(minutes)
        if hasWork { memory.work = Self.work }
        return memory
    }
}

struct OneCardPlanTests {
    private typealias Stage = OneCardStage
    private let now = OneCardStage.now
    private static let pine = OneCardMemory.Given(
        answerID: "h", entryID: "q", threadID: "harbor", name: "Harbor", words: "Pine sent",
        sendsAt: OneCardStage.now + 4, at: OneCardStage.now - 1)

    private func plan(_ memory: OneCardMemory, only id: String? = nil, at time: Date? = nil) -> OneCardPlan {
        OneCardPlan(memory, only: id, at: time ?? now)
    }

    @Test func putsTheMostUrgentInFrontAndSaysHowManyWait() throws {
        let stage = Stage(entries: [
            Stage.entry("q", "question"), Stage.entry("s", "stuck", of: "Orchard"),
            Stage.entry("l1", "loose"), Stage.entry("l2", "loose"),
        ])
        let first = try #require(plan(stage.read()).entries.first)
        guard case .card(let stop, let count, let asOf) = first.face else {
            Issue.record("No card")
            return
        }
        #expect(stop.id == "s" && count == 3, "Loose ends are one")
        #expect(asOf == nil)
    }

    @Test func showsUndoThenTheNextCardWithoutAskingAgain() throws {
        var stage = Stage(entries: [Stage.entry("r", "ready", of: "Lantern")])
        stage.held = [Stage.answer("h", to: "q", of: "Harbor", seconds: 4)]
        stage.memory.given = [Self.pine]
        let plan = plan(stage.read())
        #expect(plan.entries.map(\.date) == [now, now + 4, Stage.at(60)])
        guard case .sent(let given, let next, let left) = plan.entries[0].face else {
            Issue.record("No way back")
            return
        }
        #expect(given.words == "Pine sent" && next?.id == "r" && left == 1)
        guard case .card(let stop, let count, _) = plan.entries[1].face else {
            Issue.record("No next card")
            return
        }
        #expect(stop.id == "r" && count == 1)
        #expect(plan.asksAgain > now + 60)
    }

    @Test func knowsAnswersGivenElsewhere() {
        var stage = Stage()
        stage.held = [
            Stage.answer("a", to: "x", of: "Lantern", seconds: 2),
            Stage.answer("b", to: "y", of: "Harbor", seconds: 4),
            Stage.answer("c", to: "z", of: "Harbor", seconds: -1),
        ]
        guard case .sent(let given, nil, 0) = plan(stage.read()).entries[0].face else {
            Issue.record("No way back")
            return
        }
        #expect(given.answerID == "b", "The last one that can still be taken back")
        #expect(given.name == "Harbor" && given.words == "Pine")
        guard case .calm = plan(stage.read(), only: "fern").entries[0].face else {
            Issue.record("Another coordinator's answer")
            return
        }
    }

    @Test func countsAnAnswerEvenIfTheServerIsGoneSince() {
        var memory = Stage(entries: [Stage.entry("q", "question")]).read(-20)
        memory.given = [Self.pine]
        memory.fail(URLError(.timedOut))
        let faces = plan(memory).entries.map(\.face)
        guard case .sent = faces[0], case .calm = faces[1] else {
            Issue.record("The question is asked again")
            return
        }
    }

    @Test func keepsWhatWasTickedOffOnTheListForAsLongAsItCanBeTakenBack() throws {
        let loose = [
            Stage.entry("l1", "loose", text: "Look", minutes: -9),
            Stage.entry("l3", "loose", text: "Take", minutes: -5),
        ]
        func tick(_ id: String, seconds: Double) throws -> OneCardMemory.Given {
            let queue = Stage(entries: [Stage.entry(id, "loose", text: "Tell", minutes: -7)]).queue
            let entry = try #require(PluginAnswer.result(Attention.self, queue).entries.first)
            return .init(
                answerID: id, entryID: id, threadID: "harbor", name: "Harbor", words: "Done",
                sendsAt: now + seconds, at: now - 1, thing: .init(entry))
        }
        var stage = Stage(entries: loose)
        stage.memory.given = [try tick("l2", seconds: 2), try tick("l4", seconds: 4)]
        stage.held = [
            Stage.answer("l2", to: "l2", of: "Harbor", seconds: 2),
            Stage.answer("l4", to: "l4", of: "Harbor", seconds: 4),
        ]
        let entries = plan(stage.read()).entries
        #expect(entries.prefix(3).map(\.date) == [now, now + 2, now + 4])
        guard case .ticked(let both, let rest) = entries[0].face,
            case .ticked(let last, _) = entries[1].face, case .card(_, 1, _) = entries[2].face
        else {
            Issue.record("They leave the list at once")
            return
        }
        let rows = OneCardThing.list(rest, ticked: both)
        #expect(rows.map(\.id) == ["l1", "l2", "l4", "l3"], "Each stays where it was")
        #expect(rows.map(\.isTicked) == [false, true, true, false])
        #expect(last.map(\.entryID) == ["l4"])

        // What's asked in the meantime comes first.
        stage.entries.append(Stage.entry("q", "question"))
        guard case .sent = plan(stage.read()).entries[0].face else {
            Issue.record("The list hides a question")
            return
        }
    }

    @Test func neverLetsAClockThatIsAheadKeepUndoLonger() {
        var stage = Stage()
        stage.held = [Stage.answer("h", to: "q", of: "Harbor", seconds: 300)]
        #expect(plan(stage.read()).entries[1].date == now + 5)
    }

    @Test func saysBrieflyThatAnAnswerDidNotGetThrough() {
        var memory = Stage(entries: [Stage.entry("q", "question")]).read()
        let trouble = OneCardMemory.Trouble(
            name: "Harbor", words: "Not sent", reason: "The server is out of reach", at: now)
        memory.trouble = trouble
        let entries = plan(memory).entries
        #expect(entries[0].face == .trouble(trouble))
        #expect(entries[1].date == now + OneCardPlan.troubleTime)
        guard case .card = entries[1].face else {
            Issue.record("The question is gone")
            return
        }
        guard case .card = plan(memory, at: now + 9).entries[0].face else {
            Issue.record("It says so for too long")
            return
        }
    }

    @Test func keepsTheLastCardAndItsTimeForAnHour() {
        var memory = Stage(entries: [Stage.entry("q", "question")]).read(-20)
        memory.fail(URLError(.notConnectedToInternet))
        let plan = plan(memory)
        guard case .card(_, _, let asOf) = plan.entries[0].face else {
            Issue.record("A failed read took the card away")
            return
        }
        #expect(asOf == Stage.at(-20))
        #expect(plan.entries.last == .init(date: Stage.at(40), face: .silent(since: Stage.at(-20))))
        #expect(plan.asksAgain == Stage.at(15), "It tries again sooner")
        let later = self.plan(memory, at: Stage.at(41))
        #expect(later.entries == [.init(date: Stage.at(41), face: .silent(since: Stage.at(-20)))])
        #expect(OneCardPlan(OneCardMemory(), only: nil, at: now).entries.map(\.face) == [.silent(since: nil)])
    }

    @Test func saysWhatItNeeds() {
        func face(_ error: any Error, on server: Bool = true) -> OneCardFace {
            var memory = Stage(entries: [Stage.entry("q", "question")]).read()
            if server {
                memory.server = ServerProfile(
                    id: "s", label: "S", serverURL: URL(string: "http://127.0.0.1:9")!, mode: .direct)
            }
            memory.fail(error)
            return plan(memory).entries[0].face
        }
        #expect(face(ServerLink.Failure.needsApp, on: false) == .needs(.server))
        #expect(face(ServerLink.Failure.needsApp) == .needs(.signIn))
        #expect(face(ServerLink.Failure.status(401)) == .needs(.signIn))
        #expect(face(ServerLink.Failure.status(404)) == .needs(.plugin))
    }

    @Test func asksLessOftenAtNightAndStaysWithinWhatWidgetsGet() {
        var time = Calendar.current.startOfDay(for: now)
        let end = time + 24 * 60 * 60
        var count = 0
        while time < end {
            var memory = Stage().read()
            memory.readAt = time
            let plan = plan(memory, at: time)
            #expect(plan.entries.last!.date > plan.asksAgain, "It's old before it asks again")
            time = plan.asksAgain
            count += 1
        }
        #expect((30...40).contains(count), "\(count) a day")
    }

    @Test func showsOneCoordinatorsThingsOrHowItIsDoing() {
        let stage = Stage(entries: [
            Stage.entry("s", "stuck", of: "Orchard"), Stage.entry("q", "question"),
        ])
        guard case .card(let stop, let count, _) = plan(stage.read(), only: "harbor").entries[0].face
        else {
            Issue.record("No card")
            return
        }
        #expect(stop.id == "q" && count == 1)
        guard case .calm(let calm) = plan(stage.read(), only: "fern").entries[0].face else {
            Issue.record("Nothing waits at Fern")
            return
        }
        #expect(calm.name == "Fern" && calm.headline == "Dark mode is in review")
        #expect(calm.water != nil && calm.at == now)
        guard case .calm(let all) = plan(Stage().read()).entries[0].face,
            case .calm(let dry) = plan(Stage().read(hasWork: false)).entries[0].face
        else {
            Issue.record("Something waits")
            return
        }
        #expect(all.water != nil && all.water != calm.water && dry.water == nil)
    }

    @Test func comparesWhatIsShownAndNothingElse() throws {
        func gist(_ entries: [String], held: [String] = []) -> String {
            plan(Stage(entries: entries, held: held).read()).gist
        }
        let question = Stage.entry("q", "question", waiting: 2)
        let held = [Stage.answer("h", to: "x", of: "Fern", seconds: 4)]
        #expect(gist([question]) == gist([question], held: held), "Undo goes by itself")
        #expect(gist([question]) != gist([Stage.entry("q", "question", waiting: 3)]))
        #expect(gist([question]) != gist([]))
        let attention = try PluginAnswer.result(Attention.self, Stage(entries: [question]).queue)
        #expect(OneCardPlan.gist(of: attention, only: nil) == gist([question]))
    }
}

struct OneCardOfferTests {
    private typealias Stage = OneCardStage

    private func offers(_ entry: String) throws -> [OneCardOffer] {
        let attention = try PluginAnswer.result(Attention.self, Stage(entries: [entry]).queue)
        return OneCardOffer.all(for: try #require(attention.stops.first))
    }

    @Test func offersThreeAnswersAndTheSuggestedOneAmongThem() throws {
        let colors = ["Lagoon #1FA2C9", "Teal #12A594", "Pine #1D7F56", "Sand #D9C39A"]
        let offers = try offers(
            Stage.entry("q", "question", options: colors, recommended: "Sand #D9C39A"))
        #expect(offers.map(\.title) == ["Lagoon", "Teal", "Sand"])
        #expect(offers.map(\.isMain) == [false, false, true])
        #expect(offers.last?.swatch == "#D9C39A")
        #expect(offers.last?.entryID == "q" && offers.last?.id == "Sand #D9C39A")
    }

    @Test func offersNothingThatCannotBeReadToTheEnd() throws {
        func small(_ suggested: String) throws -> [OneCardOffer] {
            let entry = Stage.entry("q", "question", options: [suggested, "No"], recommended: suggested)
            let attention = try PluginAnswer.result(Attention.self, Stage(entries: [entry]).queue)
            return OneCardOffer.one(for: try #require(attention.stops.first))
        }
        #expect(try small("Keep them for a year").map(\.title) == ["Keep them for a year"])
        #expect(try small("Keep them for a year and warn everybody").isEmpty)
        let long = String(repeating: "word ", count: 14)
        #expect(
            try offers(Stage.entry("q", "question", options: [long, "No"], recommended: long)).isEmpty)
    }

    @Test func hasNoButtonThatOnlyOpensTheApp() throws {
        let part = #"{"id":"a","prompt":"A?","multiSelect":false,"allowFreeText":true,"options":[]}"#
        for entry in [
            Stage.entry("k", "secret"),
            Stage.entry("p", "plan", options: ["allow", "deny"]),
            Stage.entry("q", "question", more: #","questions":[\#(part),\#(part)]"#),
            Stage.entry("q", "question"), Stage.entry("r", "ready"), Stage.entry("l", "loose"),
        ] {
            #expect(try offers(entry).isEmpty, "\(entry)")
        }
    }

    @Test func allowsACommandOnlyWhereAllOfItShows() throws {
        func command(_ text: String?) throws -> [OneCardOffer] {
            try offers(Stage.entry("a", "approval", detail: text, options: ["allow", "deny"]))
        }
        #expect(try command("git status --short").map(\.title) == ["Allow once", "Don’t allow"])
        #expect(try command("git status --short").allSatisfy { !$0.isMain })
        for hidden in ["ls\nrm -rf build", String(repeating: "x", count: 61), nil] {
            #expect(try command(hidden).isEmpty)
        }
    }

    @Test func asksWhoeverIsStuck() throws {
        let offers = try offers(Stage.entry("s", "stuck", of: "Orchard"))
        #expect(offers.map(\.title) == ["Ask Orchard", "Continue"] && offers[0].isMain)
    }
}

@MainActor
struct WidgetCallsTests {
    private typealias Stage = OneCardStage

    @Test func callsOnlyIfAWidgetWouldShowSomethingElse() async throws {
        var widgets: [String?] = []
        var memory = Stage(entries: [Stage.entry("q", "question")]).read()
        memory.shown = ["all": OneCardPlan(memory, only: nil, at: Stage.now).gist]
        var count = 0
        let calls = WidgetCalls(
            ThreadBoard(),
            world: .init(widgets: { widgets }, memory: { memory }, call: { count += 1 }))
        let same = try #require(memory.attention)
        var other = same
        other.entries = []

        await calls.check(other, at: Stage.now)
        #expect(count == 0, "There's no widget")
        widgets = [nil, nil]
        await calls.check(same, at: Stage.now)
        #expect(count == 0, "It shows that already")
        await calls.check(other, at: Stage.now)
        await calls.check(other, at: Stage.at(1))
        #expect(count == 1, "Once for the same news")
        await calls.check(same, at: Stage.at(61))
        #expect(count == 2, "By then it says it has no news")
        widgets = ["fern"]
        await calls.check(same, at: Stage.now)
        #expect(count == 3, "One with a coordinator hasn't shown anything yet")
    }
}
