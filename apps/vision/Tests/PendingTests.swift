import Foundation
import Testing

@testable import BBVision

/// What waits in a thread, apart from what the engine makes of it.
@MainActor
struct PendingTests {
    @Test func findsItsNewNeighbours() throws {
        let ids = ["a", "b", "c"]
        let up = try #require(Pending.neighbours(of: "b", in: ids, movedBy: -1))
        #expect(up.previous == nil && up.next == "a")
        let down = try #require(Pending.neighbours(of: "a", in: ids, movedBy: 1))
        #expect(down.previous == "b" && down.next == "c")
        let last = try #require(Pending.neighbours(of: "b", in: ids, movedBy: 1))
        #expect(last.previous == "c" && last.next == nil)
    }

    @Test func staysAtTheEnds() {
        #expect(Pending.neighbours(of: "a", in: ["a", "b"], movedBy: -1) == nil)
        #expect(Pending.neighbours(of: "b", in: ["a", "b"], movedBy: 1) == nil)
        #expect(Pending.neighbours(of: "z", in: ["a", "b"], movedBy: 1) == nil)
    }

    @Test func leavesOutQuestionsWithoutAnAnswer() throws {
        let body = try #require(
            ThreadAsk.resolution([
                "a": .init(selected: ["1"]), "b": .init(freeText: "Both"), "c": .init(),
            ]))
        #expect(
            String(decoding: body, as: UTF8.self) == """
                {"answers":{"a":{"selected":["1"]},"b":{"freeText":"Both","selected":[]}},\
                "kind":"user_answer"}
                """)
    }

    @Test func answersWithSecretsByTheirNames() throws {
        let body = try #require(ThreadAsk.Secrets.response(["KEY": "a\"b", "TOKEN": "c"]))
        #expect(
            String(decoding: body, as: UTF8.self)
                == #"{"value":{"values":{"KEY":"a\"b","TOKEN":"c"}}}"#)
    }

    @Test(arguments: [
        ("plain", true), ("with space ", true), ("it's # fine", true), (#"it's "fine""#, true),
        ("", false), ("two\nlines", false), (#"it's "not" #1"#, false),
        (String(repeating: "x", count: 16 * 1024 + 1), false),
    ])
    func knowsWhatASecretsFileCanHold(_ value: String, _ isFine: Bool) {
        #expect(ThreadAsk.Secrets.canKeep(value) == isFine)
    }

    @Test func wantsAnAnswerToWhatIsRequired() {
        func question(_ id: String, isRequired: Bool?) -> DecisionInbox.Inquiry.Question {
            .init(
                id: id, prompt: id, multiSelect: false, allowFreeText: true, isRequired: isRequired,
                options: [])
        }
        let questions = [question("a", isRequired: nil), question("b", isRequired: false)]
        #expect(!questions.areAnswered(by: [:]))
        #expect(!questions.areAnswered(by: ["b": .init(freeText: "No")]))
        #expect(questions.areAnswered(by: ["a": .init(freeText: "Yes")]))
        #expect(![question("b", isRequired: false)].areAnswered(by: ["b": .init()]))
    }
}
