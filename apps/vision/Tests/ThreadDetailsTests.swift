import Foundation
import Testing

@testable import BBVision

/// What the details of a thread say, and in which words.
struct ThreadDetailsTests {
    private func pull(
        _ state: String, _ attention: String, _ checks: String, failed: Int = 0,
        mergeability: String = "blocked"
    ) throws -> PullRequest {
        try JSONDecoder().decode(
            PullRequest.self,
            from: Data(
                """
                {"number":1,"title":"A","url":"https://example.com/1","state":"\(state)",
                 "attention":"\(attention)","mergeability":{"state":"\(mergeability)"},
                 "checks":{"state":"\(checks)","failedCount":\(failed),"pendingCount":1}}
                """.utf8))
    }

    @Test func saysHowAPullRequestStands() throws {
        #expect(try pull("open", "checks_failed", "failing", failed: 2).standing == "2 checks fail")
        #expect(try pull("open", "ready_to_merge", "passing").standing == "Checks are green")
        #expect(try pull("draft", "checks_pending", "pending").standing == "Draft, a check is running")
        #expect(try pull("open", "conflicts", "passing").standing == "Conflicts with its base")
        #expect(try pull("merged", "merged", "passing").standing == "Merged")
    }

    @Test func offersToMergeOnlyWhatGitHubTakes() throws {
        #expect(try pull("open", "ready_to_merge", "passing", mergeability: "mergeable").canMerge)
        #expect(try !pull("open", "ready_to_merge", "passing").canMerge)
        #expect(try !pull("draft", "none", "passing", mergeability: "mergeable").canMerge)
    }

    @Test func addsUpTheChangesOfAllFolders() throws {
        let row = #"{"outcome":"available","workspace":{"allChanges":{"insertions":3,"deletions":1,"fileCount":2}}}"#
        func changes(_ rows: String) throws -> ThreadFacts.Changes? {
            try ThreadFacts.Changes(
                ThreadFacts.changes(Data(#"{"ok":true,"result":{\#(rows)}}"#.utf8)).values)
        }
        #expect(
            try changes(#""a":\#(row),"b":\#(row),"c":{"outcome":"failed","message":"No"}"#)
                == .init(files: 4, insertions: 6, deletions: 2))
        #expect(try changes(#""c":{"outcome":"failed","message":"No"}"#) == nil)
    }

    @Test func sumsUpPullRequests() throws {
        let merged = try pull("merged", "merged", "passing")
        let ready = try pull("open", "ready_to_merge", "passing")
        let broken = try pull("open", "checks_failed", "failing", failed: 2)
        func figure(_ pulls: PullRequest...) -> ThreadFigure? { .pulls(pulls) }
        #expect(figure() == nil)
        #expect(figure(ready, merged)?.spoken == "1 open pull request")
        #expect(figure(ready, broken, merged)?.spoken == "2 open pull requests")
        #expect(figure(ready, broken)?.shade == .alarming && figure(ready)?.shade == ready.shade)
        #expect(figure(merged)?.spoken == "1 pull request")
    }

    @Test func sumsUpThreadsAndChanges() {
        #expect(ThreadFigure.threads([]) == nil)
        #expect(ThreadFigure.threads([.running, .idle, .running])?.spoken == "2 working threads")
        #expect(ThreadFigure.threads([.running, .needsYou])?.spoken == "1 waiting thread")
        #expect(ThreadFigure.threads([.unread, .idle])?.spoken == "2 threads")
        #expect(ThreadFigure.jobs(0) == nil && ThreadFigure.queue(1)?.spoken == "1 queued message")
        #expect(ThreadFigure.changes(.init()) == nil)
        #expect(
            ThreadFigure.changes(.init(files: 1, insertions: 6, deletions: 2))?.pieces.map(\.text)
                == ["+6", "−2"])
        let many = ThreadFigure.changes(.init(files: 9, insertions: 12_400, deletions: 0))
        #expect(many?.spoken == "12400 lines added, 0 removed")
        #expect((many?.pieces.first?.text.count ?? 9) <= 5)
    }
}

@MainActor
struct ReplyTests {
    @Test func quotesBelowWhatIsWritten() {
        #expect(Composer.quoting("One\n\nTwo\n", after: []) == [.text("> One\n>\n> Two\n")])
        #expect(
            Composer.quoting("One", after: [.text("So:")]) == [.text("So:\n> One\n")])
    }
}
