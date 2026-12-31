import Foundation
import Testing

@testable import BBVision

struct CallLookTests {
    private func content(_ look: String) throws -> CallContent {
        let json = """
            {"look": \(look), "body": {"kind": "command", "command": "ls", "output": "a", "note": null},
             "thoughts": [], "requests": []}
            """
        return try JSONDecoder().decode(CallContent.self, from: Data(json.utf8))
    }

    @Test(arguments: [
        #"{"kind":"threads","did":"told","threads":[{"id":"thr_a","title":null}],"text":"Hello"}"#,
        #"{"kind":"decision","summary":"a","items":[{"kind":"loose","text":"b","options":[],"recommended":null,"images":[],"context":[],"devices":["mac"],"state":"handedBack","answer":null}],"isReplaced":false}"#,
        #"{"kind":"snooze","until":1800000000000,"pull":"https://github.com/example/demo/pull/1","isAgain":true,"woke":{"at":1800000000000,"by":"pull","what":"New review"}}"#,
        #"{"kind":"github","did":"sent","items":[{"sort":"issue","number":1,"repo":null,"title":null}],"folder":"demo"}"#,
        #"{"kind":"results","of":"checks","passed":1,"failed":0,"running":2,"skipped":0,"failures":[]}"#,
        #"{"kind":"commit","subject":"a","files":null,"added":0,"removed":0,"branch":null}"#,
        #"{"kind":"automation","did":"changed","id":"auto_a","name":null,"schedule":null,"next":null}"#,
        #"{"kind":"status","headline":"a"}"#,
        #"{"kind":"search","query":"a","pages":[{"title":"b","url":"https://example.com"}]}"#,
        #"{"kind":"page","did":"read","pages":[{"url":"https://example.com","title":null}],"asked":"a"}"#,
        #"{"kind":"commits","items":[{"subject":"a","at":null}],"count":2}"#,
        #"{"kind":"copy","branch":null,"ahead":1,"behind":0,"changed":2,"added":0,"deleted":0,"conflicts":0,"folder":"a"}"#,
        #"{"kind":"changes","files":[{"path":"a/b.ts","added":1,"removed":2,"isRough":false}],"count":1,"added":1,"removed":2}"#,
        #"{"kind":"build","of":"types","isFailed":true,"errors":1,"warnings":0,"problems":[{"place":"a.ts:1","text":"b"}]}"#,
        #"{"kind":"file","path":"a/b.ts","skill":null,"about":null,"from":4,"others":[],"lines":["a"]}"#,
        #"{"kind":"tickets","items":[{"title":"a","customer":null,"channel":null,"platform":"slack","isResolved":null,"isUrgent":false,"url":null}],"count":1}"#,
        #"{"kind":"secret","did":"read","name":"a","vault":null}"#,
        #"{"kind":"answer","host":"a.com","path":"/","status":200,"method":"GET","fields":[{"name":"a","value":"b"}]}"#,
        #"{"kind":"download","name":"a.zip","host":"a.com"}"#,
        #"{"kind":"several","parts":[{"sign":"python","name":"python3","look":null},{"sign":null,"name":"","look":{"kind":"status","headline":"a"}}]}"#,
    ])
    func reads(_ look: String) throws {
        #expect(try content(look).look != nil)
    }

    @Test(arguments: ["null", #"{"kind":"hologram"}"#, #"{"kind":"threads","did":"sang","threads":[]}"#])
    func keepsTheOutputOfWhatItDoesNotKnow(_ look: String) throws {
        let content = try content(look)
        #expect(content.look == nil)
        #expect(content.body != nil)
    }

    @Test(arguments: [
        ([], "example/demo", nil, "example/demo"),
        ([], "example/demo", "demo", "example/demo"),
        // Its folder on that machine has another name.
        ([], "example/demo", "kiosk", "example/demo"),
        ([], "example/demo", "copy-7", nil),
        (["example/demo"], "example/demo", "copy-7", "example/demo"),
        (["example/shop", "example/demo"], "example/demo", "shop", "example/shop"),
        (["example/shop"], "example/demo", "copy-7", nil),
        (["example/shop"], nil, nil, "example/shop"),
        (["example/shop", "example/demo"], nil, nil, nil),
    ] as [(Set<String>, String?, String?, String?)])
    func findsTheRepositoryOfANumber(_ known: Set<String>, _ own: String?, _ folder: String?, _ found: String?) {
        #expect(
            ThreadBoard.repository(among: known, own: own, ownFolder: "/home/kiosk", folder: folder) == found)
    }

    @Test(arguments: [
        ("Water the kiosk by night by renovate[bot] · Pull Request #7 · example/demo", "Water the kiosk by night"),
        ("Kiosk is dry · Issue #8 · example/demo", "Kiosk is dry"),
        ("Water by night · part 2", "Water by night · part 2"),
    ])
    func leavesOutWhereATitleIsFrom(_ title: String, _ short: String) {
        #expect(GitHubLook.withoutPlace(title) == short)
    }

    // MARK: - Decisions

    private static let postedAt = 1_800_000_000_000.0

    private func decision(_ states: [(DecisionInbox.Card.Item.Kind, DecisionInbox.Card.Item.State)], isReplaced: Bool = false)
        -> CallLook.Decision
    {
        .init(
            summary: "Two things",
            items: states.enumerated().map { index, item in
                .init(
                    kind: item.0, text: "Item \(index)", options: ["A", "B"], recommended: nil, images: [], context: [], devices: [],
                    state: item.1, answer: nil)
            }, isReplaced: isReplaced)
    }

    private func card(_ summary: String = "Two things", after milliseconds: Double = 40) throws -> DecisionInbox.Card {
        let json = """
            {"threadId": "thr_a", "projectId": "proj_a", "title": "A", "at": \(Self.postedAt + milliseconds),
             "summary": "\(summary)", "items": [
               {"id": "q1", "kind": "question", "text": "Item 0", "state": "answered", "answer": "B"}]}
            """
        return try JSONDecoder().decode(DecisionInbox.Card.self, from: Data(json.utf8))
    }

    @Test func tellsRecordingsFromPictures() {
        let item = CallLook.Decision.Item(
            kind: .question, text: "Which sound?", options: ["Two glasses", "Lamp"], recommended: nil,
            images: ["/a/1.wav", "/a/lamp.png"], context: ["/a/The tide.m4a", "/a/all.png"], devices: [], state: .open)
        #expect(item.recordings == ["The tide"] && item.pictures == ["/a/all.png"])
        #expect(item.isRecording(0) && !item.isRecording(1) && item.hasPictures)
    }

    @Test func tellsHowACardStands() {
        let open = decision([(.question, .open), (.next, .sent)])
        #expect(open.standing(isCurrent: true) == .open)
        #expect(open.standing(isCurrent: false) == .closed)
        #expect(decision([(.question, .open)], isReplaced: true).standing(isCurrent: false) == .replaced)
        #expect(decision([(.question, .answered), (.loose, .handedBack)]).standing(isCurrent: false) == .answered)
        #expect(decision([(.next, .sent)], isReplaced: true).standing(isCurrent: false) == .done)
        #expect(decision([]).standing(isCurrent: true) == .nothing)
    }

    @Test func knowsItsOwnCardOnly() throws {
        let decision = decision([(.question, .open)])
        #expect(decision.isCurrent(try card(), postedAt: Self.postedAt))
        #expect(!decision.isCurrent(try card("Something else"), postedAt: Self.postedAt))
        #expect(!decision.isCurrent(try card(after: 3_600_000), postedAt: Self.postedAt))
        #expect(!decision.isCurrent(nil, postedAt: Self.postedAt))
    }

    @Test func takesTheAnswerFromTheBoard() throws {
        let joined = decision([(.question, .open), (.next, .open)]).joined(with: try card())
        #expect(joined.items.map(\.state) == [.answered, .open])
        #expect(joined.items[0].answer == "B")
        #expect(joined.question?.text == "Item 0")
    }
}
