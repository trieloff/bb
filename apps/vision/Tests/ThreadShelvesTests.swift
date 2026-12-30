import Foundation
import Testing

@testable import BBVision

struct ThreadShelvesTests {
    private static let now = Date(timeIntervalSince1970: 1000)

    private func thread(
        _ id: String, _ state: ThreadSummary.State = .idle, under parent: String? = nil,
        in project: String = "a", isPinned: Bool = false, at: Double = 0
    ) -> ThreadSummary {
        let date = Date(timeIntervalSince1970: at)
        return ThreadSummary(
            id: id, projectID: project, projectName: project.uppercased(), title: id, state: state,
            isUnread: state == .unread || state == .failed, isPinned: isPinned, updatedAt: date,
            parentID: parent, createdAt: date, attentionAt: date, pinOrder: isPinned ? id : nil)
    }

    private func projects(_ threads: [ThreadSummary]) -> [ProjectSummary] {
        let ids = ["personal", "b", "a"]
        return ids.map { id in
            ProjectSummary(
                id: id, name: id.uppercased(), isPersonal: id == "personal",
                threads: threads.filter { $0.projectID == id })
        }
    }

    private func shelves(
        _ threads: [ThreadSummary], settled: [ThreadSummary] = [],
        _ decisions: Decisions = Decisions(), arrivals: ShelfArrivals = ShelfArrivals()
    ) -> ThreadShelves {
        ThreadShelves(
            projects: projects(threads), settled: settled, decisions: decisions, arrivals: arrivals,
            at: Self.now)
    }

    private func coordinators(_ rows: [(String, load: Int, questions: Int)]) -> [String: Coordinator] {
        Dictionary(
            uniqueKeysWithValues: rows.map {
                ($0.0, Coordinator(id: $0.0, headline: nil, openQuestions: $0.2, openThreads: $0.1))
            })
    }

    /// Each section as its shelf and threads, members in brackets.
    private func outline(_ shelves: ThreadShelves) -> [String] {
        func name(_ family: ThreadFamily) -> String {
            family.members.isEmpty
                ? family.id : "\(family.id)[\(family.members.map(name).joined(separator: " "))]"
        }
        return shelves.sections.map { section in
            let groups = section.groups.map { group in
                (group.name.map { "\($0): " } ?? "")
                    + group.families.map(name).joined(separator: " ")
            }
            return "\(section.shelf): \(groups.joined(separator: ", "))"
        }
    }

    @Test func findsTheChildrenAtWork() {
        var fork = thread("fork", .running, under: "t")
        fork.isFork = true
        let threads = [
            thread("early", .running, under: "t", at: 1), thread("late", .running, under: "t", at: 2),
            thread("asks", .needsYou, under: "t"), thread("done", .unread, under: "t"),
            thread("other", .running, under: "u"), fork,
        ]
        func atWork(_ kinds: [String: Attention.Entry.Kind]) -> [String] {
            threads.atWork(for: "t") { .init(of: $0, kinds, Decisions(), at: Self.now) }.map(\.id)
        }
        #expect(atWork([:]) == ["asks", "late", "early"])
        #expect(atWork(["done": .question, "late": .loose]) == ["asks", "done", "late", "early"])
    }

    @Test func listsThreadsAsBeforeWithoutThePlugin() {
        let shelves = ThreadShelves(
            projects: projects([
                thread("old", at: 1), thread("run", .running, at: 1), thread("fail", .failed, at: 1),
                thread("run2", .running, at: 2), thread("pin", isPinned: true),
                thread("child", .running, under: "run"), thread("asks", .needsYou, under: "run"),
            ]))
        #expect(outline(shelves) == ["now: asks fail run2 run", "pinned: pin", "project: old"])
        #expect(shelves.sections.last?.title == "A")
    }

    @Test func sortsWhatThePersonCanDoFromWhatTheyWaitFor() {
        let shelves = shelves([
            thread("read", at: 1), thread("done", .unread, at: 3), thread("broken", .failed, at: 2),
            thread("busy", .running), thread("asks", .needsYou, at: 9),
            thread("pin2", isPinned: true), thread("pin1", .running, isPinned: true),
        ])
        #expect(
            outline(shelves)
                == ["pinned: asks pin1 pin2", "nextAction: done broken read", "waiting: busy"])
    }

    @Test func keepsFamiliesTogether() throws {
        let shelves = shelves([
            thread("quiet", at: 5), thread("later", .unread, under: "quiet", at: 7),
            thread("first", under: "quiet", at: 6),
            thread("parent", at: 1), thread("worker", .running, under: "parent"),
            thread("deep", under: "worker"),
            thread("asked", at: 2), thread("asking", .needsYou, under: "asked"),
            thread("failing"), thread("failed", .failed, under: "failing"),
            thread("orphan", .running, under: "gone", at: 3),
        ])
        #expect(
            outline(shelves) == [
                "pinned: asked[asking]", "nextAction: quiet[first later] failing[failed]",
                "waiting: orphan parent[worker[deep]]",
            ])
        let families = shelves.sections.flatMap(\.groups).flatMap(\.families)
        let states = Dictionary(uniqueKeysWithValues: families.map { ($0.id, $0.state) })
        #expect(states["quiet"] == .unread)
        #expect(states["parent"] == .running)
        #expect(states["asked"] == .needsYou)
        // Its parent sees to it, so the family isn't the failure.
        #expect(states["failing"] == .unread)
        #expect(try #require(families.first { $0.id == "parent" }).isAtRest == false)
        #expect(try #require(families.first { $0.id == "quiet" }).isAtRest)
    }

    @Test func breaksACircleOfParents() {
        let shelves = shelves([
            thread("a", under: "b", at: 1), thread("b", under: "a", at: 2),
            thread("self", under: "self"),
        ])
        let families = shelves.sections.flatMap(\.groups).flatMap(\.families)
        #expect(families.map { $0.members.count }.reduce(families.count, +) == 3)
    }

    @Test func listsAFamilyByItsFolds() {
        let shelves = shelves([
            thread("p"), thread("c1", under: "p", at: 1), thread("g", under: "c1"),
            thread("c2", .unread, under: "p", at: 2), thread("q"),
        ])
        let families = shelves.sections[0].groups[0].families
        let folded = ThreadListRow.rows(of: families) { _ in false }
        #expect(folded.map(\.id) == ["p", "q"])
        #expect(folded.map(\.state) == [.unread, .idle])
        let open = ThreadListRow.rows(of: families) { $0.id == "p" }
        #expect(open.map(\.id) == ["p", "c1", "c2", "q"])
        #expect(open.map(\.depth) == [0, 1, 1, 0])
        #expect(open[0].state == .idle)
        // The family goes along with its first thread.
        #expect(ThreadListRow.next(after: open[0], in: open) == "q")
        #expect(ThreadListRow.next(after: open[1], in: open) == "c2")
        #expect(ThreadListRow.next(after: open[3], in: open) == "c2")
        #expect(ThreadListRow.next(after: folded[0], in: [folded[0]]) == nil)
    }

    @Test func groupsByProjectWhenThereAreSeveral() {
        let threads = [
            thread("a1", at: 1), thread("a2", at: 2), thread("b1", in: "b"),
            thread("mine", in: "personal"), thread("b2", .running, in: "b"),
        ]
        #expect(
            outline(shelves(threads))
                == ["nextAction: B: b1, A: a2 a1, PERSONAL: mine", "waiting: B: b2"])
        #expect(
            outline(shelves(threads, Decisions(groupsByProject: false)))
                == ["nextAction: a2 a1 b1 mine", "waiting: b2"])
        #expect(outline(shelves([thread("a1"), thread("a2", at: 1)])) == ["nextAction: a2 a1"])
    }

    @Test func keepsCoordinatorsOnTheirShelf() {
        let decisions = Decisions(
            coordinators: coordinators([
                ("easy", 8, 0), ("hard", 80, 0), ("quiet", 2, 0), ("asking", 1, 1), ("snoozed", 40, 0),
                ("pinned", 40, 0), ("blocked", 40, 0),
            ]),
            snoozes: ["snoozed": .init(until: Self.now + 100, since: Self.now)])
        let shelves = shelves(
            [
                thread("easy", .running), thread("hard", .unread), thread("quiet", .unread),
                thread("asking"), thread("snoozed"), thread("pinned", .running, isPinned: true),
                thread("blocked"), thread("stuck", .needsYou, under: "blocked"),
                thread("worker", .unread, under: "easy"), thread("other", in: "b"),
            ], decisions)
        #expect(
            outline(shelves) == [
                "pinned: pinned", "coordinators: hard easy[worker] asking",
                "moreCoordinators: snoozed quiet", "nextAction: B: other, A: blocked[stuck]",
            ].map { $0.replacing("pinned: pinned", with: "pinned: A: pinned") })
        // What a worker finished is for its coordinator to read.
        let easy = shelves.sections[1].groups[0].families[1]
        #expect(easy.state == .running && !easy.isUnread)
    }

    @Test func putsThreadsAway() {
        var gone = thread("gone", at: 1)
        gone.archivedAt = Self.now - 60
        var latest = thread("latest", .unread, at: 0)
        latest.archivedAt = Self.now - 10
        var child = thread("child", under: "gone")
        child.archivedAt = Self.now - 61
        var orphan = thread("orphan", under: "awake")
        orphan.archivedAt = Self.now - 90
        func snooze(_ until: Double, since: Double = 10) -> Decisions.Snooze {
            .init(until: Self.now + until, since: Date(timeIntervalSince1970: since))
        }
        let decisions = Decisions(
            snoozes: [
                "first": snooze(300, since: 10), "last": snooze(200, since: 20),
                "awake": snooze(-1), "busy": snooze(200), "news": snooze(200),
            ])
        let shelves = shelves(
            [
                thread("first"), thread("last", .unread), thread("awake"), thread("busy", .running),
                thread("news", .unread, at: 11), thread("inside", under: "first"),
            ], settled: [gone, latest, child, orphan, thread("awake")], decisions)
        #expect(
            outline(shelves) == [
                "nextAction: news awake inside", "waiting: busy", "snoozed: last first",
                "settled: latest gone[child] orphan",
            ])
    }

    @Test func setsAsideWhatRunsByItself() {
        var review = thread("review", at: 1)
        review.originPlugin = "slopcop"
        var asking = thread("asking", .needsYou)
        asking.originPlugin = "slopcop"
        let shelves = shelves(
            [review, asking, thread("intake", .running), thread("mine")],
            Decisions(automation: ["intake"]))
        #expect(
            outline(shelves)
                == ["pinned: asking", "nextAction: mine", "slopCop: review", "automation: intake"])
    }

    @Test func keepsAThreadsPlaceWhileItStays() {
        var arrivals = ShelfArrivals()
        let before = [thread("one", at: 1), thread("two", at: 2), thread("busy", .running, at: 3)]
        arrivals.follow(before, Decisions(), at: Self.now)
        // One got renamed or answered in passing, and the last came to rest.
        let after = [thread("one", at: 9), thread("two", at: 2), thread("busy", .unread, at: 0)]
        #expect(outline(shelves(after, arrivals: arrivals)) == ["nextAction: two one busy"])
        arrivals.follow(after, Decisions(), at: Self.now)
        #expect(outline(shelves(after, arrivals: arrivals)) == ["nextAction: busy two one"])
    }
}

struct SnoozeTests {
    private let calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return calendar
    }()

    private func date(_ day: Int, _ hour: Int = 14) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour))!
    }

    private func snooze(_ day: Int, _ decisions: Decisions = Decisions(), news: Int = 1) -> QuickSnooze {
        let thread = ThreadSummary(
            id: "t", projectID: "p", projectName: "P", title: "T", state: .idle, isUnread: false,
            isPinned: false, updatedAt: date(news), attentionAt: date(news))
        return QuickSnooze(thread, decisions: decisions, at: date(day), calendar: calendar)
    }

    @Test func lastsLongerEachTime() {
        // The 1st is a Tuesday.
        #expect(snooze(1).until == date(2, 9))
        #expect(snooze(1).title == "Snooze until tomorrow")
        func again(_ step: Int, news: Int = 1) -> QuickSnooze {
            snooze(3, Decisions(steps: ["t": .init(index: step, since: date(2))]), news: news)
        }
        #expect(again(0).until == date(5, 9))
        #expect(again(3).until == date(11, 9))
        #expect(again(3).title == "Snooze for 8 days")
        #expect(again(7).title == "Snooze for 30 days")
        // Something happened in between, so it's a new decision.
        #expect(again(3, news: 3).until == date(4, 9))
    }

    @Test func leavesWorkAloneOnWeekends() {
        let decisions = Decisions(weekdayProjects: ["p"])
        #expect(snooze(4, decisions).until == date(7, 9))
        #expect(snooze(5, decisions).until == date(7, 9))
        #expect(snooze(4).until == date(5, 9))
    }

    @Test func readsThePluginsAnswers() throws {
        var decisions = Decisions()
        try DecisionsAnswer.readLifecycle(
            Data(
                """
                {"ok":true,"result":{"rows":[{"threadId":"a","snoozedUntil":2000,"snoozedAt":1000}],
                 "backoff":[{"threadId":"a","ladderStep":2,"snoozedAt":1000}],"weekdayOnlyProjectIds":["p"]}}
                """.utf8), into: &decisions)
        let since = Date(timeIntervalSince1970: 1)
        #expect(decisions.snoozes == ["a": .init(until: since + 1, since: since)])
        #expect(decisions.steps == ["a": .init(index: 2, since: since)])
        #expect(decisions.weekdayProjects == ["p"])
        #expect(
            try DecisionsAnswer.groupsByProject(
                Data(#"{"ok":true,"values":{"groupThreadsByProject":false}}"#.utf8)) == false)
        #expect(
            DecisionsAnswer.wakeTime(Data(#"{"ok":true,"result":{"snoozedUntil":2000}}"#.utf8))
                == since + 1)
    }
}

struct PullRequestTests {
    private func pull(_ state: String, _ attention: String, _ checks: String = "passing") -> String {
        """
        {"outcome":"available","pullRequest":{"number":7,"title":"T","state":"\(state)",
         "url":"https://example.test/pull/7","attention":"\(attention)",
         "checks":{"state":"\(checks)","totalCount":3,"passedCount":0,"failedCount":2,"pendingCount":1}}}
        """
    }

    @Test func saysWhatStandsInTheWay() throws {
        let rows = [
            "failing": pull("open", "checks_failed", "failing"),
            "draft": pull("draft", "draft", "pending"), "merged": pull("merged", "merged"),
            "conflicts": pull("draft", "conflicts", "failing"),
            "ready": pull("open", "ready_to_merge"), "none": #"{"outcome":"absent"}"#,
            "new": pull("open", "from_the_future"), "odd": pull("unheard_of", "none"),
        ]
        let json = rows.map { "\"\($0)\":\($1)" }.joined(separator: ",")
        let pulls = try PullRequest.byEnvironment(Data(#"{"ok":true,"result":{\#(json)}}"#.utf8))
        #expect(
            pulls.mapValues { $0.status?.label } == [
                "failing": "2 failing", "draft": "1 running", "merged": "Merged",
                "conflicts": "Conflicts", "ready": "Ready", "new": "Passing",
            ])
        #expect(pulls["failing"]?.status?.tone == .problem)
    }
}
