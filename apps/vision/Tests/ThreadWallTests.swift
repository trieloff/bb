import Foundation
import Testing

@testable import BBVision

/// What the page for a new thread offers, and how the message names it.
@MainActor
struct ThreadWallTests {
    private func shot(_ minutes: Double) -> ThreadWall.Tile {
        .shot(WallShot(id: "s\(Int(minutes))", made: Date(timeIntervalSince1970: -60 * minutes), length: nil))
    }

    private func issue(_ minutes: Double) throws -> ThreadWall.Tile {
        let json = """
            {"kind":"issue","repo":"up/garden","number":\(Int(minutes)),"title":"T","state":"open",
             "url":"https://github.com/up/garden/issues/\(Int(minutes))","updatedAt":\(-60_000 * minutes)}
            """
        return .issue(try JSONDecoder().decode(WorkHit.self, from: Data(json.utf8)), name: "#\(Int(minutes))")
    }

    @Test func hasTheNewestFirstWithoutBuryingAKind() throws {
        let (shots, issues) = ([1.0, 50, 60].map(shot), try [2.0, 3, 4, 5].map(issue))
        let all = ThreadWall.arranged(shots, issues)
        #expect(all == [shots[0], issues[0], issues[1], shots[1], issues[2], issues[3], shots[2]])
        #expect(ThreadWall.arranged([], issues) == issues)
        #expect(ThreadWall.arranged(shots, []) == shots)
    }

    @Test func namesAnIssueOfAnotherRepositoryInFull() throws {
        guard case .issue(let hit, _) = try issue(7) else { return }
        #expect(ProjectIssues(repo: "up/garden", isUpstream: true, results: []).name(of: hit) == "up/garden#7")
        #expect(ProjectIssues(repo: "up/garden", isUpstream: false, results: []).name(of: hit) == "#7")
    }

    @Test func findsTheNamesInAMessage() {
        let text = "Fix #12, a/b.c#3 (#4) not x#5, #0, #6a or https://github.com/a/b/issues/1#7"
        #expect(IssueName.all(in: [.text(text)]) == ["#12", "a/b.c#3", "#4"])
    }

    @Test func addsAndRemovesAName() {
        let empty = IssueName.adding("#7", to: [], at: 0)
        #expect(empty.0 == [.text("#7 ")] && empty.cursor == 3)
        let end = IssueName.adding("#7", to: [.text("Fix")], at: 3)
        #expect(end.0 == [.text("Fix #7 ")] && end.cursor == 7)
        let middle = IssueName.adding("#7", to: [.text("Fix now")], at: 3)
        #expect(middle.0 == [.text("Fix #7 now")])
        let back = IssueName.removing("#7", from: [.text("Fix #7 and #71")])
        #expect(back.0 == [.text("Fix and #71")] && back.cursor == 4)
        let mention = MessageDraft.Part.mention(text: "@a", resource: "{}", label: "a")
        #expect(IssueName.adding("#7", to: [mention], at: 1).0 == [mention, .text(" #7 ")])
        #expect(IssueName.removing("#7", from: [mention, .text("#7 ")]).0 == [mention])
    }

    @Test func fitsTheTilesToTheWidth() {
        #expect([358.0, 672, 816, 968].map(WallGrid.columns) == [2, 4, 5, 6])
    }
}
