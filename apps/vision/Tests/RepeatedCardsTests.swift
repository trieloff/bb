import Foundation
import Testing

@testable import BBVision

@MainActor
final class RepeatedCardsTests {
    private nonisolated static let pull = "https://github.com/example/shop/pull/215"
    private nonisolated static let other = "https://example.com/lanterns"
    /// What's in view and what has no preview.
    private var visible: Set<String> = []
    private var plain: Set<String> = []
    private var cards = RepeatedCards()
    private var left: [String: Set<URL>] = [:]

    private static func answer(_ id: String, _ links: [String], isLive: Bool = false) -> String {
        """
        {"kind":"answer","id":"\(id)","startedAt":1,"text":"See \(links.joined(separator: " and ")) for it.",
         "attachments":{"images":[],"files":[]},"isLive":\(isLive),"messageSeq":1,"seqEnd":1}
        """
    }

    private static func notice(_ id: String, _ links: [String]) -> String {
        """
        {"kind":"notice","id":"\(id)","sort":"letter","startedAt":1,"messageSeq":2,"from":null,"automationId":null,
         "title":{"segments":[],"notes":[],"tone":"default","path":null,"plain":"B"},
         "text":"See \(links.joined(separator: " and ")) for it.","attachments":{"images":[],"files":[]},"isOpen":false}
        """
    }

    private static func run(_ id: String) -> String {
        """
        {"kind":"run","id":"\(id)","startedAt":1,"isLive":false,"pictures":[],
         "calls":[{"id":"\(id)-call","title":"gh pr view","isCommand":true,"detail":null,"glyph":"terminal","tint":null,
          "state":"done","note":null,"startedAt":1,"endedAt":2,"added":0,"removed":0,"hasContent":true,
          "ports":[],"version":"1"}]}
        """
    }

    /// The number of the pages each leaves out, for those that do.
    private func sort(_ order: [String], _ rows: [String] = []) throws -> [String: Int] {
        let rows = try rows.map { try JSONDecoder().decode(TimelineRow.self, from: Data($0.utf8)) }
        _ = cards.take(rows) { $0.links.map(\.url) }
        let (before, plain, visible) = (left, plain, visible)
        left = cards.sort(
            order, isPlain: { plain.contains($0.absoluteString) }, repeated: { before[$0] ?? [] },
            visible: { visible })
        return left.mapValues(\.count).filter { $0.value > 0 }
    }

    @Test(arguments: [
        (pull, pull + "/files", true), (pull, pull + "/checks", true),
        (pull, "http://www.github.com/Example/Shop/pull/215/", true),
        (pull, pull + "#issuecomment-12", false), (pull, pull + "/commits/4f2a91c", false),
        (pull, "https://github.com/example/shop/pull/216", false),
        (other, "http://example.com/lanterns/", true), (other, "https://Example.com/lanterns", true),
        ("https://example.com", "https://example.com/", true), (other, other + "?page=2", false),
        (other, "https://example.com/Lanterns", false),
    ])
    func knowsWhatIsTheSamePage(one: String, two: String, isSame: Bool) throws {
        let (one, two) = (try #require(URL(string: one)), try #require(URL(string: two)))
        #expect((RepeatedCards.Subject(one) == RepeatedCards.Subject(two)) == isSame)
    }

    /// Whatever stands between, and also if what's left out is between them.
    @Test func showsAPageOnceAmongThoseThatFollowEachOther() throws {
        let order = ["a", "say", "letter", "run", "b"]
        let rows = [
            Self.answer("a", [Self.pull]), Self.answer("say", []), Self.notice("letter", [Self.pull + "/files"]),
            Self.run("run"), Self.answer("b", [Self.pull]),
        ]
        #expect(try sort(order, rows) == ["letter": 1, "b": 1])
        // With another card between them, it's far enough away.
        #expect(try sort(["a", "other", "b"], [Self.answer("other", [Self.other])]) == [:])
    }

    @Test func leavesOutOnlyWhatIsRepeated() throws {
        let rows = [
            Self.answer("a", [Self.pull]), Self.answer("b", [Self.pull, Self.other]),
            Self.answer("c", [Self.other]), Self.answer("d", [Self.pull]),
        ]
        #expect(try sort(["a", "b", "c", "d"], rows) == ["b": 1, "c": 1])
        #expect(left["b"] == [try #require(URL(string: Self.pull))])
        // Two addresses of one page in the same message.
        #expect(try sort(["e"], [Self.answer("e", [Self.pull, Self.pull + "/files"])]) == ["e": 1])
    }

    /// The letters stay, so only the pages count.
    @Test func goesOnPastLettersWhosePagesAreLeftOut() throws {
        let letters = [Self.notice("x", [Self.pull]), Self.notice("y", [Self.pull])].joined(separator: ",")
        let mail = #"{"kind":"mail","id":"mail","startedAt":1,"messages":[\#(letters)]}"#
        #expect(
            try sort(["a", "mail", "b"], [Self.answer("a", [Self.pull]), mail, Self.answer("b", [Self.pull])])
                == ["mail": 1, "b": 1])
    }

    @Test func countsWhatACallShows() throws {
        let order = ["run", "a"]
        #expect(try sort(order, [Self.run("run"), Self.answer("a", [Self.pull])]) == [:])
        let page = try #require(URL(string: Self.pull))
        let isNew = (cards.take(page, of: "run-call"), cards.take(page, of: "run-call"))
        #expect(isNew == (true, false))
        #expect(try sort(order) == ["a": 1])
    }

    /// Only a link's card can close and merge it.
    @Test func leavesAnOpenPullRequestToTheLink() throws {
        let previews = LinkPreviews()
        #expect(previews.isOpen(try #require(URL(string: Self.pull))))
        #expect(!previews.isOpen(try #require(URL(string: Self.other))))
    }

    @Test func goesByThoseThatHaveACard() throws {
        let order = ["a", "b"]
        plain = [Self.pull]
        let rows = [Self.answer("a", [Self.pull]), Self.answer("b", [Self.pull + "/files"])]
        #expect(try sort(order, rows) == [:])
        plain = []
        #expect(try sort(order) == ["b": 1])
    }

    /// What shows stays, and goes once nobody looks.
    @Test func leavesACardInView() throws {
        _ = try sort(["b"], [Self.answer("b", [Self.pull])])
        visible = ["b"]
        #expect(try sort(["a", "b"], [Self.answer("a", [Self.pull])]) == [:])
        #expect(cards.held == ["b"])
        visible = ["a"]
        #expect(try sort(["a", "b"]) == ["b": 1])
        #expect(cards.held.isEmpty)
    }

    /// Nor does one come in view as the first turns out to have none. What's new after it has one.
    @Test func bringsNoCardIntoView() throws {
        let rows = [Self.answer("a", [Self.pull]), Self.answer("b", [Self.pull + "/files"])]
        #expect(try sort(["a", "b"], rows) == ["b": 1])
        (visible, plain) = (["b", "c"], [Self.pull])
        #expect(try sort(["a", "b", "c"], [Self.answer("c", [Self.pull + "/checks"])]) == ["b": 1])
        #expect(cards.held == ["b"])
        visible = []
        #expect(try sort(["a", "b", "c"]) == ["c": 1])
    }

    /// An answer has cards only once it's written, and then it's in view already.
    @Test func decidesAsAnAnswerEnds() throws {
        visible = ["b"]
        let rows = [Self.answer("a", [Self.pull]), Self.answer("b", [Self.pull], isLive: true)]
        #expect(try sort(["a", "b"], rows) == [:])
        #expect(try sort(["a", "b"], [Self.answer("b", [Self.pull])]) == ["b": 1])
        #expect(cards.held.isEmpty)
    }

    @Test func guessesNoRoomForIt() throws {
        let row = try JSONDecoder().decode(TimelineRow.self, from: Data(Self.answer("a", [Self.pull]).utf8))
        let ruler = RowRuler(.init(ThreadColumn(in: 390), .large))
        ruler.hasCards = { text, repeated in text.links.contains { !repeated.contains($0.url) } }
        let page = try #require(URL(string: Self.pull))
        #expect(ruler.height(of: row) - ruler.height(of: row, repeated: [page]) > 200)
    }
}
