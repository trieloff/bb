import Testing

@testable import BBVision

struct SuggestionMatchTests {
    @Test(arguments: [
        ("Use the colors of @dar", "dar"), ("@add a dark", "add a dark"), ("/rev", "rev"),
        ("mail me@home", ""), ("one/two", ""), ("/review now", ""), ("@one\nand", ""), ("@", ""),
    ])
    func findsWhatIsLookedFor(text: String, query: String) {
        #expect(SuggestionMatch.query(in: [.text(text)], at: text.utf16.count) == query)
    }

    @Test func looksOnlyBeforeTheCursor() {
        let parts: [PageComposer.Part] = [
            .mention(json: "{}", label: "@cedar"), .text("/dark and so on"),
        ]
        #expect(SuggestionMatch.query(in: parts, at: 6) == "dark")
        #expect(SuggestionMatch.query(in: parts, at: 4) == "da")
    }

    @Test(arguments: [
        ("dar", "Add a dark mode toggle", ["dar"]), ("DAR", "darkroom", ["dar"]),
        ("so", "A person's song", ["so"]), ("dmt", "Dark mode toggle", ["D", "m", "t"]),
        ("xyz", "Dark mode", []), ("", "Dark mode", []),
    ])
    func marksWhatWasFound(query: String, title: String, letters: [String]) {
        #expect(SuggestionMatch.ranges(of: query, in: title).map { String(title[$0]) } == letters)
    }

    @Test func prefersTheStartOfAWord() throws {
        let title = "A person's song"
        let range = try #require(SuggestionMatch.ranges(of: "so", in: title).first)
        #expect(title[range.lowerBound...] == "song")
    }
}
