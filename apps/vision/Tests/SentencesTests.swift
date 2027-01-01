import Foundation
import Testing

@testable import BBVision

struct SentencesTests {
    private func all(_ text: String) -> [String] { Sentences(text).all.map { String(text[$0]) } }
    private func asked(_ text: String) -> [String] { Sentences(text).questions.map { String(text[$0]) } }

    @Test func endsNoneAtADotWithinOne() {
        #expect(all("Version 2.4 is out. Shall it go to all?") == ["Version 2.4 is out.", "Shall it go to all?"])
        #expect(all("Some names are short, e.g. Harbor or Fern. Keep them?") == ["Some names are short, e.g. Harbor or Fern.", "Keep them?"])
        #expect(all("The style is in theme.css. It has two parts.") == ["The style is in theme.css.", "It has two parts."])
        #expect(all("Es fehlt z. B. Norwegen. Soll es dazu?") == ["Es fehlt z. B. Norwegen.", "Soll es dazu?"])
        #expect(all("  One thing\n\nAnd another  ") == ["One thing", "And another"])
        #expect(all("") == [] && all(" \n ") == [])
    }

    @Test func findsWhatIsAsked() {
        #expect(asked("Two are left. Which one? It's for today.") == ["Which one?"])
        #expect(asked("Is it “ready?” Really?! No.") .last == "Really?!")
        #expect(asked("Shall it go (or wait?) Yes.").count == 1)
        #expect(asked("Look at https://example.com/find?by=name first.") == [])
        #expect(asked("It's at https://example.com/find?") == [], "An address asks nothing")
        #expect(asked("Nothing is asked.") == [])
    }

    /// Some have no space between them, and some go on small.
    @Test func endsOneAtItsQuestionMark() {
        #expect(all("準備ができました。公開しますか？はい。") == ["準備ができました。", "公開しますか？", "はい。"])
        #expect(asked("準備ができました。公開しますか？") == ["公開しますか？"])
        #expect(asked("Which one? it's for today.") == ["Which one?"])
    }

    @Test func setsTheFirstAsTheHeadline() throws {
        let words = AskedWords("Links have no preview. May I show the amount? It needs a token.", CardLinks())
        #expect(words.lead == .init(text: "Links have no preview."))
        let rest = try #require(words.rest)
        #expect(rest.text == "May I show the amount? It needs a token.")
        #expect(rest.questions.map { String(rest.text[$0]) } == ["May I show the amount?"])
    }

    @Test func marksAQuestionOnlyAmongOthers() {
        let alone = AskedWords("Which teal for the dark theme?", CardLinks())
        #expect(alone.lead.questions.isEmpty && alone.rest == nil)
        let first = AskedWords("Which teal? The header has the lighter one.", CardLinks())
        #expect(first.lead.questions.count == 1 && first.rest?.questions.isEmpty == true)
    }

    @Test func keepsLinksWhereTheyAre() throws {
        let text = "👋🏽 The guide is there. Is the draft right?"
        func link(_ words: String) throws -> CardLinks.Link {
            let range = try #require(text.range(of: words))
            return .init(
                at: range.lowerBound.utf16Offset(in: text), length: words.utf16.count, url: "https://example.com/\(words.count)")
        }
        let words = AskedWords(text, CardLinks(links: [try link("guide"), try link("draft")]))
        let rest = try #require(words.rest)
        #expect(words.lead.links.places(in: words.lead.text).map { String(words.lead.text[$0.range]) } == ["guide"])
        #expect(rest.links.places(in: rest.text).map { String(rest.text[$0.range]) } == ["draft"])
        // One that goes across the end of a sentence keeps both together.
        let across = AskedWords(text, CardLinks(links: [try link("there. Is the draft")]))
        #expect(across.rest == nil && across.lead.text == text)
    }
}
