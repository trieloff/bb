import Foundation
import Testing

@testable import BBVision

/// What the details of a thread say, and in which words.
struct ThreadDetailsTests {
    private func pull(
        _ state: String, _ attention: String, _ checks: String, failed: Int = 0,
        mergeability: String = "blocked", inMergeQueue: String? = nil
    ) throws -> PullRequest {
        try JSONDecoder().decode(
            PullRequest.self,
            from: Data(
                """
                {"number":1,"title":"A","url":"https://example.com/1","state":"\(state)",
                 "attention":"\(attention)","mergeability":{"state":"\(mergeability)"},
                 \(inMergeQueue.map { "\"inMergeQueue\":\($0)," } ?? "")
                 "checks":{"state":"\(checks)","failedCount":\(failed),"pendingCount":1}}
                """.utf8))
    }

    @Test func saysHowAPullRequestStands() throws {
        #expect(try pull("open", "checks_failed", "failing", failed: 2).standing == "2 failing")
        #expect(try pull("open", "ready_to_merge", "passing").standing == "Passing")
        #expect(try pull("draft", "checks_pending", "pending").standing == "Draft, 1 running")
        #expect(try pull("open", "conflicts", "passing").standing == "Conflicts")
        #expect(try pull("merged", "merged", "passing").standing == "Merged")
        #expect(try pull("draft", "checks_pending", "pending").standingBesideChecks == "Draft")
        #expect(try pull("open", "checks_failed", "failing", failed: 2).standingBesideChecks == "Open")
    }

    /// What bb's plugin says of the queue is newer than what waits first, and an older one
    /// only says the latter.
    @Test func knowsWhatIsInTheMergeQueue() throws {
        let queued = try pull("open", "queued", "passing", mergeability: "mergeable", inMergeQueue: "true")
        #expect(queued.sign == .pullQueued && queued.state == .open && !queued.isDone && !queued.canMerge)
        #expect(queued.standing == "Queued" && queued.spoken == "Pull request 1, in the merge queue, Passing")
        let older = try pull("open", "queued", "passing")
        #expect(older.sign == .pullQueued)
        #expect(try pull("open", "queued", "passing", inMergeQueue: "false").sign == .pull)
        #expect(try pull("open", "ready_to_merge", "passing", inMergeQueue: "null").sign == .pull)
        #expect(try pull("merged", "merged", "passing", inMergeQueue: "true").sign == .pullMerged)
        let failing = try pull("open", "checks_failed", "failing", failed: 2, inMergeQueue: "true")
        #expect(failing.sign == .pullQueued && failing.status?.tone == .problem)
        #expect(failing.standing == "Queued, 2 failing")
        #expect(ThreadFigure.pulls([queued, failing])?.spoken == "2 open pull requests, checks failed")
    }

    @Test func saysHowFarItsChecksAre() throws {
        let some = #""checks":{"state":"pending","totalCount":5,"passedCount":3,"failedCount":0,"pendingCount":1}"#
        func progress(_ checks: String) throws -> ProgressSign? {
            try JSONDecoder().decode(
                PullRequest.self,
                from: Data(
                    #"{"number":1,"title":"T","url":"https://example.test/1","state":"open","attention":"none",\#(checks)}"#
                        .utf8)
            ).checksProgress
        }
        #expect(try progress(some) == .results(passed: 3, failed: 0, running: 1, skipped: 1))
        #expect(try progress(#""checks":{"state":"pending","failedCount":0,"pendingCount":1}"#) == .running)
        #expect(try progress(#""checks":{"state":"passing","failedCount":0,"pendingCount":0}"#) == nil)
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

    @Test func listsTheCommitsOfAllFolders() throws {
        func commit(_ name: String, at time: Int) -> String {
            #"{"sha":"\#(name)\#(name)","shortSha":"\#(name)","subject":"Say \#(name)","authorName":"A","authoredAt":\#(time)}"#
        }
        let rows = #"""
            {"ok":true,"result":{
              "a":{"workspace":{"allChanges":{"insertions":0,"deletions":0,"fileCount":0},"mergeBase":{"commits":[\#(commit("b", at: 2)),\#(commit("a", at: 1))]}}},
              "b":{"workspace":{"allChanges":{"insertions":0,"deletions":0,"fileCount":0},"mergeBase":{"commits":[\#(commit("c", at: 3))]}}},
              "c":{"workspace":{"allChanges":{"insertions":0,"deletions":0,"fileCount":0},"mergeBase":null}},
              "d":{"outcome":"failed","message":"No"}}}
            """#
        #expect(try ThreadFacts.commits(Data(rows.utf8)).map(\.shortSha) == ["c", "b", "a"])
    }

    @Test func tellsWhenAParentHearsOfIt() {
        func news(_ thread: String) -> ThreadFacts.ParentNews? { ThreadFacts.parentNews(Data(thread.utf8)) }
        #expect(news(#"{"parentThreadId":"p","parentNotifications":"stuck"}"#) == .stuck)
        #expect(news(#"{"parentThreadId":null,"parentNotifications":"auto"}"#) == nil)
        // An older server doesn't say.
        #expect(news(#"{"parentThreadId":"p"}"#) == nil)
    }

    @Test func sumsUpPullRequests() throws {
        let merged = try pull("merged", "merged", "passing")
        let ready = try pull("open", "ready_to_merge", "passing")
        let broken = try pull("open", "checks_failed", "failing", failed: 2)
        func figure(_ pulls: PullRequest...) -> ThreadFigure? { .pulls(pulls) }
        #expect(figure() == nil)
        #expect(figure(ready, merged)?.spoken == "1 open pull request, checks passed")
        #expect(figure(ready, broken, merged)?.spoken == "2 open pull requests, checks failed")
        #expect(figure(broken)?.spoken == "1 open pull request, checks failed")
        #expect(figure(ready, broken)?.shade == ready.sign.shade && figure(ready, broken)?.checks == .failed)
        #expect(figure(merged)?.spoken == "1 pull request, checks passed")
    }

    @Test func sumsUpWorkersAndChanges() {
        func standings(_ states: ThreadSummary.State...) -> [ThreadSummary.Standing] {
            states.map { .init(state: $0) }
        }
        let asked = [ThreadSummary.Standing(kind: .approval, state: .running), .init(kind: .loose, state: .idle)]
        #expect(ThreadFigure.workers(asked, agents: 0)?.spoken == "1 worker waiting")
        #expect(ThreadFigure.forYou(0) == nil && ThreadFigure.forYou(3)?.spoken == "For you 3")
        #expect(ThreadFigure.workers([], agents: 0) == nil)
        #expect(ThreadFigure.workers(standings(.running, .idle, .running), agents: 2)?.spoken == "4 workers at work")
        #expect(ThreadFigure.workers(standings(.running, .needsYou), agents: 0)?.spoken == "1 worker waiting")
        #expect(ThreadFigure.workers(standings(.unread, .idle), agents: 0)?.spoken == "2 workers")
        #expect(ThreadFigure.jobs(0) == nil && ThreadFigure.queue(1)?.spoken == "1 queued message")
        #expect(ThreadFigure.changes(.init()) == nil)
        #expect(
            ThreadFigure.changes(.init(files: 1, insertions: 6, deletions: 2))?.pieces.map(\.text)
                == ["+6", "−2"])
        let many = ThreadFigure.changes(.init(files: 9, insertions: 12_400, deletions: 0))
        #expect(many?.spoken == "12400 lines added, 0 removed")
        #expect((many?.pieces.first?.text.count ?? 9) <= 5)
    }

    @Test("Lists tell only how big the changes are", arguments: [
        (0, 0, "<10"), (6, 3, "<10"), (6, 4, "10"), (99, 0, "10"), (0, 384, "100"),
        (999, 1, 1_000.formatted(.number.notation(.compactName))),
        (125_000, 384, 100_000.formatted(.number.notation(.compactName))),
    ])
    func tellsMagnitude(added: Int, removed: Int, text: String) {
        let changes = ThreadFacts.Changes(files: 1, insertions: added, deletions: removed)
        #expect(ThreadFigure.magnitude(of: changes)?.pieces.map(\.text) == [text])
    }

    @Test func tellsNoMagnitudeWithoutChanges() {
        #expect(ThreadFigure.magnitude(of: .init()) == nil)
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
