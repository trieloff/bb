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

    /// The engine counts letters the way a title here does.
    @Test func marksWhatWasFoundInWhateverWay() async throws {
        let engine = try TimelineEngine()
        try await engine.learnThreads(
            of: "p",
            #"""
            {"sections":[],"projects":[],"personalProject":{"id":"proj_personal",
            "name":"No project","threads":[{"id":"t1","title":"🥐 Crème brûlée tables",
            "projectId":"proj_personal","parentThreadId":null,"environmentId":null,
            "visibility":"visible","archivedAt":null,"updatedAt":1}]}}
            """#)
        try await engine.learnArchived(of: "p", "[]")
        for (query, letters) in [
            ("brulee", ["brûlée"]), ("talbes", ["tables"]), ("tab crem", ["Crèm", "tab"]),
        ] {
            let answer = try await engine.mentions(
                .init([
                    "server": .of("p"), "trigger": .of("@"), "query": .of(query),
                    "threadId": .raw(nil), "projectId": .raw(nil), "environmentId": .raw(nil),
                    "attachments": .raw("[]"), "coordinators": .raw("[]"),
                    "finds": .raw("[]"), "shown": .raw("[]"),
                    "isAll": .of(true),
                ]))
            let item = try #require(answer.groups.first?.items.first)
            #expect(item.marked.map { String(item.title[$0]) } == letters)
        }
    }
}
