import Foundation
import Testing

@testable import BBVision

@MainActor
struct DecisionTests {
    /// Shaped as bb-decisions' lib/decisions-contract.ts has it.
    private static let answer = """
        {"ok":true,"result":{
          "failed":[{"threadId":"f","projectId":"p","projectName":"App","title":"Build","at":2000,
            "detail":null,"archived":true,"parentTitle":"Release"}],
          "questions":[{"threadId":"q","projectId":"p","projectName":null,"title":"Notes","at":3000,
            "interactionId":"int","via":"resolve","questions":[
              {"id":"a","prompt":"Names?","multiSelect":false,"allowFreeText":true,"options":[
                {"value":"y","label":"Yes (Recommended)","description":"By handle"},
                {"value":"n","label":"No"}]}]}],
          "approvals":[{"threadId":"v","projectId":"p","title":"Deploy","at":1,"detail":"rm x"}],
          "cards":[
            {"threadId":"c","projectId":"p","title":"Icon","at":5000,"postedAt":4000,"summary":"Two left",
             "items":[
              {"id":"q1","kind":"question","text":"Colour?","options":["Teal","Blue"],
               "recommended":"Teal","images":["a.png","b.png"],"state":"open"},
              {"id":"n1","kind":"next","text":"Merge","state":"sent"},
              {"id":"x","kind":"poll","text":"From a newer version","state":"open"},
              {"id":"l1","kind":"loose","text":"Contrast","state":"open"}]},
            {"threadId":"broken"}],
          "stalled":[{"threadId":"s","projectId":"p","title":"Trace","at":1,"excerpt":"Now"}],
          "unread":[],
          "fyi":[{"threadId":"z","title":"Index"}],
          "idleMinutes":60,"generatedAt":1}}
        """

    private func inbox() throws -> DecisionInbox {
        try DecisionsAnswer.inbox(Data(Self.answer.utf8))
    }

    @Test func readsWhatWaits() throws {
        let inbox = try inbox()
        #expect(inbox.count == 5, "Finished turns with nothing in them don't count")
        #expect(inbox.failures.first?.isArchived == true)
        #expect(inbox.failures.first?.parentTitle == "Release")
        #expect(inbox.approvals.first?.detail == "rm x")
        #expect(inbox.stalled.first?.excerpt == "Now")
        #expect(inbox.quiet.map(\.threadId) == ["z"])

        let inquiry = try #require(inbox.inquiries.first)
        #expect(inquiry.questions.isSimple)
        #expect(inquiry.questions[0].options.map(\.title) == ["Yes", "No"])
        #expect(inquiry.questions[0].options.map(\.isRecommended) == [true, false])
    }

    @Test func listsWhatWaitsWithTheMostUrgentFirst() throws {
        let inbox = try inbox()
        #expect(inbox.groups.map(\.kind) == [.failed, .questions, .cards, .stalled])
        #expect(
            inbox.entries.map(\.id)
                == ["failure/f", "inquiry/int", "approval/v", "card/c", "stalled/s"])
        #expect(
            inbox.entries.map(\.gist)
                == [
                    "Worker of Release. It was archived after it failed.", "Names?", "rm x",
                    "Colour?", "Now",
                ])
        #expect(inbox.entries.compactMap(\.outline) == ["1 question · 1 open"])
    }

    @Test func goesOnToTheNextEntry() {
        let next = { DecisionInbox.successor(of: $0, in: $1, before: ["a", "b", "c", "d"]) }
        #expect(next(nil, ["a", "b"]) == "a")
        #expect(next("b", ["new", "a", "b", "c", "d"]) == "b", "It still waits")
        #expect(next("b", ["a", "c", "d"]) == "c")
        #expect(next("b", ["a", "d"]) == "d", "The next one was dealt with as well")
        #expect(next("d", ["a", "b", "c"]) == "c")
        #expect(next("gone", ["a", "b"]) == "a")
        #expect(next("d", []) == nil)
    }

    @Test func skipsWhatItDoesNotKnow() throws {
        let inbox = try inbox()
        #expect(inbox.cards.count == 1)
        let card = try #require(inbox.card(of: "c"))
        #expect(card.items.map(\.id) == ["q1", "n1", "l1"])
        #expect(card.outline == "1 question · 1 open")
        #expect(card.isOpen)
        #expect(inbox.card(of: "q") == nil)
    }

    @Test func saysHowOldAnEntryIs() throws {
        let failure = try #require(try inbox().failures.first?.subject)
        #expect(failure.caption(at: Date(timeIntervalSince1970: 30)) == "App · now")
        let later = failure.caption(at: Date(timeIntervalSince1970: 1_000_000))
        #expect(later.hasPrefix("App · "))
        #expect(!later.hasSuffix("now"))
    }

    @Test func callsThePlugin() throws {
        let inbox = try inbox()
        let card = try #require(inbox.cards.first)
        let inquiry = try #require(inbox.inquiries.first)
        func body(_ call: DecisionCall) -> String {
            call.body.map { String(decoding: $0, as: UTF8.self) } ?? ""
        }

        let answer = DecisionCall.act(.answer("Teal"), on: card.items[0], of: "c")
        #expect(answer.request.path == "plugins/decisions/rpc/actOnCard")
        #expect(answer.part == "q1")
        #expect(
            body(answer) == #"{"action":"answer","answer":"Teal","itemId":"q1","threadId":"c"}"#)
        #expect(
            body(.act(.handBack, on: card.items[2], of: "c"))
                == #"{"action":"handBack","itemId":"l1","threadId":"c"}"#)
        #expect(
            body(.answer(inquiry, with: ["a": .init(selected: ["y"])]))
                == #"{"answers":{"a":{"selected":["y"]}},"interactionId":"int","threadId":"q","via":"resolve"}"#)
        #expect(
            body(.answer(inquiry, with: ["a": .init(freeText: "Later")]))
                == #"{"answers":{"a":{"freeText":"Later","selected":[]}},"interactionId":"int","threadId":"q","via":"resolve"}"#)
        #expect(body(.snooze(card.subject)) == #"{"projectId":"p","threadId":"c"}"#)

        let many = (0..<250).map { "thr_\($0)" }
        struct Read: Decodable { let threadIds: [String] }
        let read = try JSONDecoder().decode(Read.self, from: try #require(DecisionCall.markRead(many).body))
        #expect(read.threadIds.count == 200)
    }

    @Test func tellsWhyNothingHappened() {
        func refusal(_ result: String) -> String? {
            DecisionsAnswer.refusal(Data(#"{"ok":true,"result":\#(result)}"#.utf8))
        }
        #expect(refusal(#"{"ok":true}"#) == nil)
        #expect(refusal(#"{"snoozedUntil":1}"#) == nil)
        #expect(refusal(#"{"ok":false,"reason":"This card is gone."}"#) == "This card is gone.")
        #expect(refusal(#"{"ok":false}"#) != nil)
    }
}
