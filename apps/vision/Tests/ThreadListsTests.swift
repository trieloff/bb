import Foundation
import Testing

@testable import BBVision

struct ThreadListsTests {
    private static let now = Date(timeIntervalSince1970: 100_000)

    private func thread(
        _ id: String, _ state: ThreadSummary.State = .idle, under parent: String? = nil,
        in project: String = "a", isPinned: Bool = false, at: Double = 0
    ) -> ThreadSummary {
        let date = Date(timeIntervalSince1970: at)
        return ThreadSummary(
            id: id, projectID: project, projectName: project.uppercased(), title: id, state: state,
            isUnread: state == .unread || state == .failed, isPinned: isPinned, updatedAt: date,
            parentID: parent, createdAt: date, attentionAt: date, statusChangedAt: date,
            pinOrder: isPinned ? id : nil)
    }

    private func coordinator(
        _ id: String, load: Int = 9, open: Int? = nil, hours: [Double?] = []
    ) -> (String, Coordinator) {
        (
            id,
            Coordinator(
                id: id, headline: nil, openQuestions: 0, openThreads: load,
                metrics: open.map { .init(open: $0, draft: 0, failing: 0, issues: 0) },
                resolutionHours: hours)
        )
    }

    @Test func namesTheProjectsUsedLast() {
        func project(_ id: String, isPersonal: Bool = false, _ threads: [ThreadSummary]) -> ProjectSummary {
            ProjectSummary(id: id, name: id, isPersonal: isPersonal, threads: threads)
        }
        let projects = [
            project("old", [thread("1", at: 10), thread("2", under: "1", at: 90)]),
            project("empty", []), project("own", isPersonal: true, [thread("3", at: 80)]),
            project("new", [thread("4", at: 5), thread("5", at: 20)]),
        ]
        // What an agent's worker does isn't the person's doing.
        #expect(projects.recent.map(\.id) == ["new", "old"])
    }

    @Test func listsTheProjectsNoCoordinatorLooksAfter() {
        func project(_ id: String, _ threads: [ThreadSummary] = [], madeAt: Double = 0) -> ProjectSummary {
            ProjectSummary(
                id: id, name: id, isPersonal: id == "own",
                createdAt: Date(timeIntervalSince1970: madeAt), threads: threads)
        }
        let projects = [
            project("own", [thread("both", in: "own"), thread("one", in: "own")]),
            project("zoo"), project("cart", [thread("old", in: "cart")]), project("docs", madeAt: 30),
            project("shop"), project("app", [thread("1", in: "app", at: 20)]),
        ]
        func others(
            _ order: CoordinatorOrder, _ looksAfter: [String: [String]?],
            _ states: [String: ProjectState] = [:]
        ) -> OtherProjects {
            let coordinators = looksAfter.map { id, projects in
                Coordinator(id: id, projectIDs: projects, headline: nil, openQuestions: 0, openThreads: 0)
            }
            return OtherProjects(
                projects,
                decisions: Decisions(
                    coordinators: Dictionary(uniqueKeysWithValues: coordinators.map { ($0.id, $0) }),
                    projects: states),
                by: order)
        }
        // All that one looks after are left out, not only the one it's in.
        let some = others(.hardest, ["one": ["shop"], "both": ["zoo", "docs"]])
        #expect(some.current.map(\.id) == ["app", "cart"])
        #expect(others(.name, [:]).current.map(\.id) == ["app", "cart", "docs", "shop", "zoo"])
        // An older plugin doesn't say which they are.
        #expect(others(.name, ["old": nil]).current.map(\.id) == ["app", "docs", "shop", "zoo"])
        // One may have its thread in a project it doesn't look after.
        #expect(others(.name, ["old": ["zoo"]]).current.map(\.id) == ["app", "cart", "docs", "shop"])

        let states = [
            "zoo": ProjectState(usedAt: Date(timeIntervalSince1970: 25)),
            "app": ProjectState(usedAt: Date(timeIntervalSince1970: 5)),
            "shop": ProjectState(isArchived: true), "cart": ProjectState(isArchived: true),
        ]
        let known = others(.activity, [:], states)
        #expect(known.current.map(\.id) == ["docs", "zoo", "app"], "Archived threads count as use")
        #expect(known.archived.map(\.id) == ["cart", "shop"])
        #expect(others(.name, ["old": ["shop"]], states).archived.map(\.id) == ["cart"])
    }

    @Test func readsTheStatesOfProjects() throws {
        let answer = #"""
            {"result":{"projects":[
              {"projectId":"a","archivedThreadUsedAt":2000,"isArchived":true},
              {"projectId":"b","archivedThreadUsedAt":null,"isArchived":false}]}}
            """#
        #expect(
            try DecisionsAnswer.projects(Data(answer.utf8)) == [
                "a": ProjectState(usedAt: Date(timeIntervalSince1970: 2), isArchived: true),
                "b": ProjectState(),
            ])
    }

    private func entry(
        _ thread: String, _ kind: Attention.Entry.Kind, of coordinator: String? = nil
    ) -> Attention.Entry {
        Attention.Entry(
            id: "\(thread)-\(kind)", kind: kind, threadID: thread, projectID: "a", title: thread,
            coordinator: coordinator.map { .init(threadID: $0, title: $0) }, since: .distantPast,
            text: "")
    }

    private func lists(
        _ threads: [ThreadSummary], _ coordinators: [(String, Coordinator)]? = nil,
        waiting: [Attention.Entry] = [], snoozed: [String] = [], opened: Set<String> = []
    ) -> ThreadLists {
        var decisions = coordinators.map {
            Decisions(coordinators: Dictionary(uniqueKeysWithValues: $0))
        }
        for id in snoozed {
            decisions?.snoozes[id] = .init(
                until: Self.now + 1000, since: Date(timeIntervalSince1970: 50_000))
        }
        return ThreadLists(
            threads: threads, decisions: decisions, attention: Attention(entries: waiting),
            opened: opened, at: Self.now)
    }

    /// Something on its card doesn't mean that the agent has stopped.
    @Test func saysThatAThreadWorksWhateverWaits() {
        let working = ThreadFamily(thread("a", .running))
        #expect(working.status(with: .ready) == "Working")
        #expect(working.status(with: .question) == "Working")
        #expect(working.status(with: nil) == "Working")
        #expect(ThreadFamily(thread("a", .needsYou)).status(with: .question) == "Question")
        #expect(ThreadFamily(thread("a")).status(with: .ready) == "Next step")
        #expect(ThreadFamily(thread("a")).status(with: nil) == nil)
    }

    @Test func listsWhatACoordinatorStartedByItself() {
        let lists = lists(
            [
                thread("Harbor Coordinator", .running, at: 1),
                thread("worker", .running, under: "Harbor Coordinator", at: 2),
                thread("helper", .running, under: "worker", at: 3),
                thread("report", .unread, under: "Harbor Coordinator", at: 4),
                thread("other", .running, in: "b", at: 5),
            ], [coordinator("Harbor Coordinator")])
        #expect(lists.working.map(\.id) == ["other", "worker"])
        #expect(lists.unread.map(\.id) == ["report"])
        #expect(lists.coordinators.map(\.count) == [3])
        #expect(lists.places.names["helper"] == "Harbor")
        #expect(lists.places.names["other"] == "B")
        #expect(lists.places.names["Harbor Coordinator"] == "A")
    }

    @Test func speaksForAFamilyThroughTheOneWithNews() {
        let families = lists([
            thread("root", at: 9), thread("early", .unread, under: "root", at: 2),
            thread("late", .unread, under: "root", at: 3),
        ]).unread
        #expect(families.map(\.id) == ["root"])
        #expect(families.first?.speaker.id == "late")
        #expect(families.first?.unreadThreads.map(\.id) == ["early", "late"])

        let working = lists([thread("root"), thread("busy", .running, under: "root")]).working
        #expect(working.first?.worker.id == "busy")
    }

    @Test func leavesOutWhatIsPutAway() {
        let threads = [
            thread("asks", .needsYou), thread("failed", .failed), thread("snoozed", .unread),
            thread("resting", .unread, isPinned: true), thread("calm", .unread),
        ]
        var asking = threads[0]
        asking.isUnread = true
        let all = lists(
            [asking] + threads.dropFirst(), [coordinator("calm")],
            waiting: [entry("asks", .question)], snoozed: ["snoozed", "calm"])
        #expect(Set(all.unread.map(\.id)) == ["asks", "failed"])
        #expect(all.pinned.map(\.id) == ["resting"])
        #expect(all.places.signs == ["asks": .question])
    }

    @Test func hasEachThreadOnceInTheFirstPlaceItFits() {
        let lists = lists(
            [
                thread("Harbor Coordinator", isPinned: true),
                thread("worker", .running, under: "Harbor Coordinator", at: 2),
                thread("pinned", .running, isPinned: true), thread("busy", .running),
                thread("news", .unread, at: 3), thread("helper", .running, under: "news"),
            ], [coordinator("Harbor Coordinator")])
        // A coordinator is only in the tab that has them, pinned or not.
        #expect(lists.pinned.map(\.id) == ["pinned"])
        #expect(lists.coordinators.map(\.id) == ["Harbor Coordinator"])
        #expect(lists.unread.map(\.id) == ["news"])
        #expect(Set(lists.working.map(\.id)) == ["busy", "worker"])
    }

    @Test func keepsTheThreadBeingRead() {
        let threads = [thread("read", at: 2), thread("news", .unread, at: 1), thread("old")]
        #expect(lists(threads).unread.map(\.id) == ["news"])
        #expect(lists(threads, opened: ["read"]).unread.map(\.id) == ["read", "news"])
    }

    /// Where the news of its thread had it, not where the family's first one would.
    @Test func keepsTheFamiliesOfThreadsJustRead() {
        let opened: Set = ["late", "early", "read"]
        let families = lists(
            [
                thread("root", at: 1), thread("late", under: "root", at: 5),
                thread("early", under: "root", at: 2), thread("news", .unread, at: 3),
                thread("more", .unread, at: 7), thread("read", at: 4), thread("old", at: 6),
            ], opened: opened
        ).unread
        #expect(families.map(\.id) == ["more", "root", "read", "news"])
        #expect(families[1].speaker(insteadOf: opened).id == "late")
        #expect(families[1].speaker(insteadOf: []).id == "root")
        #expect(families[3].speaker(insteadOf: opened).id == "news")
    }

    @Test func worksWithoutThePlugin() {
        let lists = lists([thread("a", .running), thread("b", .unread), thread("c", isPinned: true)])
        #expect(lists.working.map(\.id) == ["a"] && lists.unread.map(\.id) == ["b"])
        #expect(lists.pinned.map(\.id) == ["c"] && lists.coordinators.isEmpty)
    }

    @Test func sortsCoordinators() {
        let known = [
            coordinator("Birch Coordinator", load: 1, open: 3),
            coordinator("cedar", load: 400), coordinator("Dune", load: 20, open: 7),
            coordinator("Alder", load: 30, hours: [90, 90]), coordinator("Elm", load: 1),
        ]
        let threads = known.enumerated().map { thread($1.0, at: Double($0)) }
        let waiting = [
            entry("x", .question, of: "Dune"), entry("cedar", .loose), entry("Elm", .failed),
        ]
        func sort(_ order: CoordinatorOrder, _ entries: [Attention.Entry] = []) -> [String] {
            let decisions = Decisions(coordinators: Dictionary(uniqueKeysWithValues: known))
            return order.sort(
                lists(threads, known).coordinators, decisions, Attention(entries: entries),
                at: Self.now
            ).map(\.id)
        }
        #expect(sort(.hardest, waiting) == ["Elm", "Dune", "cedar", "Alder", "Birch Coordinator"])
        #expect(sort(.hardest) == ["Alder", "cedar", "Dune", "Birch Coordinator", "Elm"])
        #expect(sort(.name) == ["Alder", "Birch Coordinator", "cedar", "Dune", "Elm"])
        #expect(sort(.activity).first == "Elm")
        #expect(sort(.pulls).prefix(2) == ["Dune", "Birch Coordinator"])
    }

    @Test func countsTheCoordinatorsWithNews() {
        let known = ["read", "news", "failed", "works", "asks", "snoozed"].map {
            coordinator($0, load: 1)
        }
        let threads = [
            thread("read"), thread("news", .unread), thread("failed", .failed),
            thread("works", .running), thread("asks", .needsYou), thread("snoozed", .unread),
            thread("other", .unread), thread("helper", .unread, under: "read"),
        ]
        var decisions = Decisions(coordinators: Dictionary(uniqueKeysWithValues: known))
        decisions.snoozes["snoozed"] = .init(until: Self.now + 1000, since: Self.now)
        #expect(
            threads.filter { decisions.hasNews($0, at: Self.now) }.map(\.id) == ["news", "failed"])

        // They're before the calm ones, also while the person reads one.
        func first(_ count: Int, opened: Set<String> = []) -> Set<String> {
            let families = lists(threads, known).coordinators
            let sorted = CoordinatorOrder.hardest.sort(
                families, decisions, nil, opened: opened, at: Self.now)
            return Set(sorted.prefix(count).map(\.id))
        }
        #expect(first(3) == ["news", "failed", "works"])
        #expect(first(4, opened: ["read"]) == ["news", "failed", "works", "read"])
    }

    @Test func takesTheWordsFromAnAnswer() {
        let answer = """
            ## Done

            > **Both** tests pass, see [the run](https://example.com).

            ```sh
            make test
            ```
            | a | b |
            - [x] It was the `cookie` name.
            1. Next
            """
        #expect(
            Excerpt.lines(of: answer)
                == "Both tests pass, see the run. It was the cookie name. Next")
        #expect(Excerpt.lines(of: "") == "")
        #expect(Excerpt.lines(of: "# Done") == "Done")
        #expect(Excerpt.lines(of: String(repeating: "word ", count: 500)).count <= 280)
    }

    @Test func findsTheNextRuns() throws {
        let rows = """
            {"ok":true,"result":[
              {"id":"a","name":"Late","enabled":true,"nextRunAt":300000000},
              {"id":"b","name":"Paused","enabled":false,"nextRunAt":150000000},
              {"id":"c","name":"Next","enabled":true,"nextRunAt":200000000},
              {"id":"d","name":"Over","enabled":true,"nextRunAt":50000000},
              {"id":"x","problem":"invalid-stored-data"}]}
            """
        #expect(
            try ThreadNews.appointments(Data(rows.utf8), after: Self.now).map(\.name)
                == ["Next", "Late"])
        #expect(
            try ThreadNews.names(Data(rows.utf8))
                == ["a": "Late", "b": "Paused", "c": "Next", "d": "Over"])
    }

    @Test func goesOnToTheNextThread() {
        let families = lists([
            thread("a", .running, at: 3), thread("b", .running, at: 2),
            thread("under b", under: "b"), thread("c", .running, at: 1),
        ]).working
        let order = ThreadOrder(families: families, open: ["b"])
        #expect(order.next(after: "b") == "c")
        #expect(order.next(after: "under b") == "c")
        #expect(order.next(after: "c") == "under b")
        #expect(families[1].chosen(from: ["b", "under b"]).map(\.id) == ["b"])
    }
}
