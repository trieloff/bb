import Foundation
import Testing

@testable import BBVision

@MainActor
struct CoordinatorTests {
    /// Shaped as bb-decisions' lib/decisions-contract.ts has it.
    private static let answer = """
        {"ok":true,"result":{"coordinators":[
          {"threadId":"thr_a","projectId":"p","headline":"Queue 2744 when green","headlineAt":1,
           "openThreads":3,"openQuestions":2,
           "metrics":{"repo":"o/r","prOpen":3,"prDraft":1,"prFailing":2,"issuesOpen":90,
             "closedPerDay":4,"drainDays":20,"threadsForWeek":3,"mttr":[null,0.5,30],"computedAt":1}},
          {"threadId":"thr_b","projectId":"q","headline":null,"headlineAt":null,"openThreads":0,
           "openQuestions":0,"metrics":null,
           "threadStats":{"scope":"workers","resolved":7,"mttr":[null,2]}},
          {"threadId":"thr_c","projectId":"r","headline":null,"headlineAt":null,"openThreads":0,
           "openQuestions":0,"metrics":null}]}}
        """

    @Test func readsThePluginsAnswers() throws {
        let rows = try DecisionsAnswer.coordinators(Data(Self.answer.utf8))
        let first = try #require(rows["thr_a"])
        #expect(first.metrics == .init(open: 3, draft: 1, failing: 2, issues: 90))
        #expect(first.resolutionHours == [nil, 0.5, 30])
        #expect(first.load == 97)
        #expect(!first.isQuiet)
        #expect(
            CoordinatorDetails(coordinator: first).counts.map(\.value) == [2, 3, 1, 2, 90])
        #expect(rows["thr_b"]?.archivedWorkers == 7)
        #expect(rows["thr_b"]?.isQuiet == true)
        #expect(rows["thr_c"]?.difficulty == nil)

        let lifecycle = #"{"ok":true,"result":{"rows":[{"threadId":"thr_a","snoozedUntil":2000,"snoozedAt":1}]}}"#
        #expect(
            try DecisionsAnswer.snoozes(Data(lifecycle.utf8))
                == ["thr_a": Date(timeIntervalSince1970: 2)])
        let wake = ThreadBoard.request(.wake, threadID: "thr_a")
        #expect(wake.path == "plugins/decisions/rpc/unsnooze")
        #expect(wake.body.map { String(decoding: $0, as: UTF8.self) } == #"{"threadId":"thr_a"}"#)
    }

    private func thread(
        _ id: String, _ state: ThreadSummary.State = .idle, isPinned: Bool = false, at: Double = 0
    ) -> ThreadSummary {
        ThreadSummary(
            id: id, projectID: "p", projectName: "App", title: id, state: state, isUnread: false,
            isPinned: isPinned, updatedAt: Date(timeIntervalSince1970: at))
    }

    private func shelves(_ threads: [ThreadSummary], _ decisions: Decisions) -> ThreadShelves {
        ThreadShelves(
            projects: [ProjectSummary(id: "p", name: "App", threads: threads)],
            decisions: decisions, at: Date(timeIntervalSince1970: 100))
    }

    @Test func keepsCoordinatorsOnTheirShelf() {
        func coordinator(_ id: String, load: Int, questions: Int = 0) -> Coordinator {
            Coordinator(id: id, headline: nil, openQuestions: questions, openThreads: load)
        }
        let rows = [
            coordinator("easy", load: 8), coordinator("hard", load: 80),
            coordinator("quiet", load: 2), coordinator("asking", load: 1, questions: 1),
            coordinator("snoozed", load: 40), coordinator("pinned", load: 40),
            coordinator("blocked", load: 40),
        ]
        let decisions = Decisions(
            coordinators: Dictionary(uniqueKeysWithValues: rows.map { ($0.id, $0) }),
            snoozes: ["snoozed": Date(timeIntervalSince1970: 200)])
        let shelves = shelves(
            [
                thread("easy", .running), thread("hard", .unread), thread("quiet", .unread),
                thread("asking"), thread("snoozed"), thread("pinned", .running, isPinned: true),
                thread("blocked", .needsYou), thread("worker", .running), thread("other"),
            ], decisions)
        #expect(shelves.now.map(\.id) == ["blocked", "worker"])
        #expect(shelves.pinned.map(\.id) == ["pinned"])
        #expect(shelves.coordinators.map(\.id) == ["hard", "easy", "asking"])
        #expect(shelves.moreCoordinators.map(\.id) == ["snoozed", "quiet"])
        #expect(shelves.projects.flatMap(\.threads).map(\.id) == ["other"])
    }

    @Test func foldsSnoozedThreadsUntilTheyWake() {
        let decisions = Decisions(
            snoozes: [
                "late": Date(timeIntervalSince1970: 300), "soon": Date(timeIntervalSince1970: 200),
                "awake": Date(timeIntervalSince1970: 50), "busy": Date(timeIntervalSince1970: 200),
            ])
        let shelves = shelves(
            [thread("late"), thread("soon", .unread), thread("awake"), thread("busy", .running)],
            decisions)
        #expect(shelves.snoozed.map(\.id) == ["soon", "late"])
        #expect(shelves.now.map(\.id) == ["busy"])
        #expect(shelves.projects.flatMap(\.threads).map(\.id) == ["awake"])
    }

    @Test func listsThreadsAsBeforeWithoutThePlugin() {
        let shelves = shelves(
            [
                thread("old", at: 1), thread("run", .running, at: 1), thread("fail", .failed, at: 1),
                thread("run2", .running, at: 2), thread("pin", isPinned: true),
            ], Decisions())
        #expect(shelves.now.map(\.id) == ["fail", "run2", "run"])
        #expect(shelves.pinned.map(\.id) == ["pin"])
        #expect(shelves.projects.flatMap(\.threads).map(\.id) == ["old"])
        #expect(shelves.coordinators.isEmpty && shelves.moreCoordinators.isEmpty)
    }

    @Test func plotsSlowerWorkHigher() {
        #expect(ResolutionSparkline.position(100) < ResolutionSparkline.position(1))
        #expect(ResolutionSparkline.position(1) < ResolutionSparkline.position(0.1))
        #expect(ResolutionSparkline.position(5000) == ResolutionSparkline.position(100))
    }
}
