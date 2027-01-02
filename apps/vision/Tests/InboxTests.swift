import Foundation
import Testing

@testable import BBVision

private func entry(
    _ id: String, _ kind: Attention.Entry.Kind = .question, since: Double = 0
) -> Attention.Entry {
    var entry = Attention.Entry(
        id: id, kind: kind, threadID: "thread-\(id)", projectID: "p", title: "Harbor Coordinator",
        since: Date(timeIntervalSince1970: since), text: "Text of \(id)")
    entry.source = .card(itemID: "item-\(id)")
    return entry
}

private func question(
    _ id: String, _ options: [String] = ["a", "b"], many: Bool = false, required: Bool? = nil
) -> Attention.Entry.Question {
    .init(
        id: id, prompt: "\(id)?", multiSelect: many, allowFreeText: true, isRequired: required,
        options: options.map { .init(value: $0, label: $0) })
}

@MainActor
struct InboxFocusTests {
    private let focus = InboxFocus()
    private let all = [entry("a"), entry("b", since: 1), entry("c", since: 2)]

    init() {
        focus.pause = .zero
        focus.tickTime = .milliseconds(50)
    }

    /// They're no stop, so the Inbox is empty with only them. One that's ticked off stays there.
    @Test func keepsWhatIsForOthersApart() async throws {
        var mac = entry("m", .loose)
        mac.devices = [.mac]
        var attention = Attention()
        attention.entries = [mac]
        attention = attention.meant(for: .iphone)
        focus.follow(attention, first: nil)
        #expect(focus.stops.isEmpty && focus.shown == nil)
        #expect(focus.elsewhere.map(\.id) == ["m"])
        focus.showsElsewhere = true
        focus.tick(mac, on: ThreadBoard())
        focus.follow(attention.settling(["m"]), first: nil)
        #expect(focus.stops.isEmpty && focus.elsewhere.map(\.id) == ["m"] && focus.ticks.map(\.id) == ["m"])
        focus.clearTicks()
        #expect(focus.elsewhere.isEmpty && !focus.showsElsewhere)
    }

    @Test func goesOnToTheNextOnceOneIsAnswered() async {
        focus.follow(Attention(entries: all), first: nil)
        #expect(focus.shown?.id == "a" && focus.place == 1)
        focus.move(by: 1)
        #expect(focus.shown?.id == "b")
        focus.follow(Attention(entries: [all[0], all[2]]), first: nil)
        #expect(focus.shown?.id == "b", "It goes from under the finger")
        #expect(await soon { focus.shown?.id == "c" })
        focus.follow(Attention(), first: nil)
        #expect(await soon { focus.shown == nil })
        #expect(focus.shown == nil && focus.stops.isEmpty)
    }

    @Test func saysFromWhichSideTheNextOneComes() async {
        focus.follow(Attention(entries: all), first: nil)
        #expect(focus.arrival == nil, "The first one is simply there")
        focus.go(to: "c")
        #expect(focus.arrival?.side == .after)
        focus.go(to: "b")
        #expect(focus.arrival?.side == .before)

        // One that's answered leaves its place to the next.
        focus.follow(Attention(entries: [all[0], all[2]]), first: nil)
        #expect(await soon { focus.shown?.id == "c" })
        #expect(focus.arrival?.side == .after)
        // After the last one it's the first again.
        focus.follow(Attention(entries: [all[0]]), first: nil)
        #expect(await soon { focus.shown?.id == "a" })
        #expect(focus.arrival?.side == .before)
        focus.follow(Attention(), first: nil)
        #expect(await soon { focus.shown == nil })
        #expect(focus.arrival != nil && focus.arrival?.side == nil)
    }

    /// In the order in which they come up as one after the other is answered.
    @Test func knowsWhatComesNext() async {
        #expect(focus.next(2).isEmpty)
        focus.follow(Attention(entries: all), first: nil)
        #expect(focus.next(2).map(\.id) == ["b", "c"])
        #expect(focus.next(1).map(\.id) == ["b"])
        focus.go(to: "b")
        #expect(focus.next(2).map(\.id) == ["c", "a"])
        // While the one that's answered is still there to see, the next one has its place.
        focus.pause = .milliseconds(200)
        focus.follow(Attention(entries: [all[0], all[2]]), first: nil)
        #expect(focus.shown?.id == "b" && focus.next(2).map(\.id) == ["c", "a"])
        #expect(await soon { focus.shown?.id == "c" })
        #expect(focus.next(2).map(\.id) == ["a"])
    }

    @Test func isThereAtOnceForTheKeys() {
        focus.follow(Attention(entries: all), first: nil)
        focus.go(to: "b")
        focus.move(by: 1, atOnce: true)
        #expect(focus.shown?.id == "c" && focus.arrival == nil)
    }

    @Test func tellsWhichOneCameBack() async {
        let board = ThreadBoard()
        focus.follow(Attention(entries: all), first: nil)
        for _ in 0..<2 {
            focus.give(all[0].act(.done), to: all[0], saying: "Done", on: board)
            #expect(focus.returned == nil)
            focus.follow(Attention(entries: [all[1], all[2]]), first: nil)
            focus.follow(Attention(entries: all), first: nil)
            #expect(focus.returned == "a")
        }
        // Not what's new.
        focus.follow(Attention(entries: all + [entry("d", since: 3)]), first: nil)
        #expect(focus.returned == "a")
    }

    @Test func goesBackToTheCardThatWasInFront() {
        let second = Attention.Entry(
            id: "second", kind: .question, threadID: "thread-a", projectID: "p", title: "Harbor",
            since: Date(timeIntervalSince1970: 1), text: "Another")
        let loose = entry("d", .loose)
        focus.follow(Attention(entries: [all[0], second, all[2], loose]), first: nil)
        let thread = ThreadReference(profileID: "s", threadID: "thread-a", projectID: "p")
        var stop = Journey.Stop(thread: thread, tab: .inbox, isCard: true, entry: "second")
        focus.go(to: "c")
        #expect(focus.goBack(to: stop) && focus.shown?.id == "second")
        #expect(focus.goBack(to: .init(tab: .inbox, isCard: true)) && focus.shown?.id == "loose")
        // Once it's answered, the thread's other one is next.
        focus.follow(Attention(entries: [all[0], all[2]]), first: nil)
        #expect(focus.goBack(to: stop) && focus.selection == "a")
        stop.thread = ThreadReference(profileID: "s", threadID: "gone", projectID: "p")
        #expect(!focus.goBack(to: stop) && focus.selection == "a")
    }

    @Test func unfoldsWhatIsChosenInTheInboxOnly() async {
        focus.unfolds = true
        focus.follow(Attention(entries: all), first: nil)
        #expect(focus.unfolded == nil)
        focus.unfold("b", in: "thread-b")
        focus.isInFront = true
        #expect(focus.unfolded?.entryID == "a")
        focus.fold()
        focus.move(by: 1)
        #expect(focus.unfolded?.entryID == "b" && focus.unfolded?.threadID == "thread-b")
        focus.follow(Attention(entries: [all[0], all[2]]), first: nil)
        #expect(focus.front(of: [])?.id == "b", "It goes from under the finger")
        #expect(await soon { focus.shown?.id == "c" })
        #expect(focus.unfolded?.entryID == "c")
        focus.isInFront = false
        #expect(focus.unfolded == nil)
    }

    @Test func goesThroughWhatOneThreadWaitsFor() {
        focus.unfolds = true
        focus.unfold("a", in: "coordinator")
        focus.turn(to: all[1], in: "coordinator")
        #expect(focus.front(of: all)?.id == "b")
        #expect(focus.front(of: [all[0], all[2]])?.id == "a", "One that's answered stays")
    }

    @Test func staysWithOneWhileOthersComeAndGo() {
        focus.follow(Attention(entries: [all[1]]), first: nil)
        focus.follow(Attention(entries: all), first: nil)
        #expect(focus.shown?.id == "b" && focus.place == 2)
        focus.move(by: 5)
        #expect(focus.shown?.id == "b", "There's nothing there")
    }

    @Test func putsAThreadsThingsFirstAndShowsThem() {
        focus.follow(Attention(entries: all), first: "thread-c")
        focus.reveal(nil, of: "thread-c")
        #expect(focus.stops.map(\.id) == ["c", "a", "b"] && focus.shown?.id == "c")
        focus.follow(Attention(entries: all), first: nil)
        #expect(focus.shown?.id == "c" && focus.place == 3, "It loses its place")
    }

    @Test func goesToWhatSomeoneCameForOnceItIsThere() {
        let few = Attention(entries: [all[0], all[1]])
        func look(_ attention: Attention?) {
            focus.follow(attention, first: "thread-c")
            focus.seek("c", of: "thread-c")
        }
        look(nil)
        look(few)
        #expect(focus.shown?.id == "a")
        look(Attention(entries: all))
        #expect(focus.shown?.id == "c")
        focus.move(by: 1)
        look(Attention(entries: all))
        #expect(focus.shown?.id == "a", "It takes the person back")
        focus.seek(nil, of: nil)
        look(Attention(entries: all))
        #expect(focus.shown?.id == "c", "The same link works only once")
    }

    @Test(arguments: [true, false])
    func doesNotGoThereAnyMoreOnce(someoneWentOn: Bool) {
        focus.searchTime = someoneWentOn ? .seconds(10) : .zero
        focus.follow(Attention(entries: [all[0], all[1]]), first: "thread-c")
        focus.seek("c", of: "thread-c")
        if someoneWentOn { focus.move(by: 1) }
        let before = focus.shown?.id
        focus.follow(Attention(entries: all), first: "thread-c")
        focus.seek("c", of: "thread-c")
        #expect(focus.shown?.id == before)
    }

    @Test func keepsWhatWasBegunOnEach() {
        focus.follow(Attention(entries: all), first: nil)
        focus.words(for: all[0]).wrappedValue = "A bit darker"
        focus.move(by: 1)
        #expect(focus.words(for: all[1]).wrappedValue.isEmpty)
        focus.move(by: -1)
        #expect(focus.words(for: all[0]).wrappedValue == "A bit darker")
    }

    @Test func findsWhatElseTheSameOneWantsAlsoAmongSmallThings() throws {
        let harbor = Attention.Entry.Coordinator(threadID: "harbor", title: "Harbor Coordinator")
        var waiting = [entry("a"), entry("b"), entry("x", .loose), entry("y", .loose)]
        for index in [0, 2] { waiting[index].coordinator = harbor }
        focus.follow(Attention(entries: waiting), first: nil)
        let others = focus.others(of: try #require(focus.stops.first { $0.id == "a" }))
        #expect(others.map(\.entry.id) == ["x"] && others.map(\.stop.id) == ["loose"])
    }

    @Test func leavesATickInViewForAMoment() async {
        let ends = [entry("x", .loose), entry("y", .loose, since: 1)]
        let board = ThreadBoard()
        focus.follow(Attention(entries: ends), first: nil)
        focus.tick(ends[0], on: board)
        focus.follow(Attention(entries: [ends[1]]), first: nil)
        #expect(focus.shown?.entries.map(\.id) == ["x", "y"], "It jumps out of view")
        #expect(await soon { focus.shown?.entries.count == 1 })
        #expect(focus.shown?.entries.map(\.id) == ["y"] && focus.ticks.isEmpty)
    }

    /// The row stays, without its tick, while the server is asked.
    @Test func takesATickOffAtOnceAndPutsItBackIfTheServerRefuses() async {
        final class Server { var (isHeld, isLost) = (false, false) }
        let (board, server, end) = (ThreadBoard(), Server(), entry("x", .loose))
        focus.tickTime = .seconds(600)
        board.desk.attach { _ in
            _ = await soon { !server.isHeld }
            if server.isLost { throw URLError(.notConnectedToInternet) }
            return Data(#"{"result":{"ok":true,"answerId":"h1","sendsAt":1}}"#.utf8)
        }
        board.desk.receive(Attention(entries: [end]), asOf: .now)
        focus.follow(board.desk.attention, first: nil)
        focus.tick(end, on: board)
        #expect(await board.desk.answer(end.act(.done), saying: "Done"))
        focus.follow(board.desk.attention, first: nil)
        #expect(focus.isTicked(end, on: board))

        (server.isHeld, server.isLost) = (true, true)
        focus.untick(end, on: board)
        #expect(await soon { !focus.isTicked(end, on: board) })
        #expect(focus.stops.flatMap(\.entries).map(\.id) == ["x"])
        server.isHeld = false
        #expect(await soon { focus.isTicked(end, on: board) })
        #expect(board.desk.failure?.entryID == "x")
    }

    @Test func takesTheTickOffWhatComesBack() {
        let ends = [entry("x", .loose)]
        focus.follow(Attention(entries: ends), first: nil)
        focus.tick(ends[0], on: ThreadBoard())
        focus.follow(Attention(entries: ends), first: nil)
        #expect(focus.ticks.count == 1, "The answer was still on its way")
        focus.follow(Attention(), first: nil)
        focus.follow(Attention(entries: ends), first: nil)
        #expect(focus.ticks.isEmpty)
    }
}

struct InboxDraftTests {
    @Test func goesThroughQuestionsOneByOne() {
        let questions = [question("day"), question("places", many: true), question("names", [])]
        var draft = InboxDraft()
        draft.pick("a", for: questions[0])
        #expect(draft.front(of: questions)?.id == "places")
        draft.pick("a", for: questions[1])
        draft.pick("b", for: questions[1])
        draft.pick("a", for: questions[1])
        #expect(draft.front(of: questions)?.id == "places", "There may be more to choose")
        draft.finish(questions[1])
        #expect(!draft.canFinish(questions[2]))
        draft.write("  Everyone ", for: questions[2])
        draft.finish(questions[2])
        #expect(draft.front(of: questions) == nil)

        draft.reopened = "day"
        #expect(draft.front(of: questions)?.id == "day")
        draft.pick("b", for: questions[0])
        #expect(draft.front(of: questions) == nil, "The others have to be answered again")
        let answers = draft.answers(to: questions)
        #expect(answers["day"]?.selected == ["b"] && answers["places"]?.selected == ["b"])
        #expect(answers["names"]?.freeText == "Everyone")
    }

    @Test func sendsNothingEmpty() {
        let optional = question("note", [], required: false)
        var draft = InboxDraft()
        draft.write("   ", for: optional)
        #expect(draft.canFinish(optional) && draft.answers(to: [optional]).isEmpty)
        let own = question("day")
        draft.pick("a", for: own)
        draft.write("On Friday", for: own)
        #expect(draft.reply(to: own).selected.isEmpty, "Both would go out")
    }

    @Test func answersOneQuestionWithSeveralValues() {
        var one = entry("q")
        #expect(one.form == nil)
        one.multiSelect = true
        #expect(one.form?.count == 1)
        let answer = one.answer(["only": .init(selected: ["a", "b"])])
        #expect(answer.values == ["a", "b"] && answer.replies.isEmpty)
        one.questions = [question("day"), question("places")]
        #expect(one.answer(["day": .init(selected: ["a"])]).replies["day"]?.selected == ["a"])
    }

    @Test func offersWordsWhereTheyAreAnAnswer() {
        var asked = entry("q")
        #expect(asked.replyAction == nil)
        asked.allowsText = true
        #expect(asked.reply(" Orange ")?.text == "Orange" && asked.reply("  ") == nil)
        #expect(asked.replyAction == .answer)
        let stuck = entry("s", .stuck)
        #expect(stuck.reply("Go on")?.action == .ask && stuck.suggestedWords != nil)
    }

    @Test func knowsASuggestionByItsLabel() {
        let option = Attention.Entry.Option(value: "v", label: "In the header (Recommended)")
        #expect(option.isSuggested && option.title == "In the header")
        #expect(!Attention.Entry.Option(value: "v", label: "Recommended by all").isSuggested)
    }
}

struct PlanTextTests {
    private let plan = PlanText(
        """
        # Split the editor

        1. Move the **model** out.
        2. Build both.

        - A note
        """)

    @Test func hasItsStepsOneByOne() {
        let steps = plan.parts.compactMap { part in
            if case .step(_, let item) = part { item.words } else { nil }
        }
        #expect(steps == ["1. Move the model out.", "2. Build both."] && plan.parts.count == 4)
    }

    @Test func quotesTheStepAWishIsAbout() {
        #expect(plan.words(wishes: [2: "On one machine"], more: " Soon ")
            == "> 2. Build both.\nOn one machine\n\nSoon")
        #expect(plan.words(wishes: [1: "  "], more: "") == nil)
    }
}

struct LaterTimeTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()

    private func titles(_ day: Int, _ hour: Int) throws -> [String] {
        // The 7th of June 2026 is a Sunday.
        let now = try #require(
            calendar.date(from: DateComponents(year: 2026, month: 6, day: day, hour: hour)))
        let times = LaterTime.all(from: now, in: calendar)
        #expect(times.allSatisfy { $0.date > now } && times.map(\.date) == times.map(\.date).sorted())
        return times.map(\.title)
    }

    @Test func offersEachTimeOnce() throws {
        #expect(
            try titles(3, 14) == ["1 hour", "Tonight", "Tomorrow", "Monday"])
        #expect(try titles(3, 18) == ["1 hour", "Tomorrow", "Monday"])
        #expect(try titles(7, 20) == ["1 hour", "Tomorrow"])
        #expect(try titles(8, 10).last == "Monday")
    }
}

struct DictationTests {
    @Test func sendsWhatWasSaidAsAForm() throws {
        let request = Dictation.request(Data("sound".utf8), boundary: "b")
        #expect(request.bodyType == "multipart/form-data; boundary=b")
        #expect(
            String(decoding: try #require(request.body), as: UTF8.self)
                == "--b\r\nContent-Disposition: form-data; name=\"file\"; filename=\"voice.m4a\"\r\n"
                + "Content-Type: audio/mp4\r\n\r\nsound\r\n--b--\r\n")
    }
}
