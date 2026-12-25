import Testing

@testable import BBVision

struct SuggestionMatchTests {
    private func query(_ text: String, commands: Set<Character> = ["/"]) -> String? {
        SuggestionMatch.find(in: [.text(text)], at: text.utf16.count, commands: commands)?.query
    }

    @Test(arguments: [
        ("Use the colors of @dar", "dar"), ("@add a dark", "add a dark"), ("/rev", "rev"),
        ("mail me@home", nil), ("one/two", nil), ("/review now", nil), ("@one\nand", nil),
        ("@", ""), ("See #12", "12"), ("(@read", "read"), ("@ alone", nil), ("$fix", nil),
    ])
    func findsWhatIsLookedFor(text: String, found: String?) {
        #expect(query(text) == found)
    }

    @Test func goesByWhatTheAgentsCommandsBeginWith() {
        #expect(query("$fix", commands: ["$"]) == "fix")
        #expect(query("/fix", commands: ["$"]) == nil)
    }

    @Test func looksOnlyBeforeTheCursor() throws {
        let parts: [MessageDraft.Part] = [
            .mention(text: "@cedar", resource: "{}", label: "cedar"), .text(" /dark and so on"),
        ]
        let found = try #require(SuggestionMatch.find(in: parts, at: 5))
        #expect(found.trigger == "/" && found.query == "da" && found.start == 2 && found.end == 5)
        #expect(SuggestionMatch.find(in: parts, at: 1) == nil)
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
