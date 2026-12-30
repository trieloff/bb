import Foundation
import SwiftUI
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
        #expect(
            first.metrics
                == .init(
                    open: 3, draft: 1, failing: 2, issues: 90, drainDays: 20))
        #expect(first.resolutionHours == [nil, 0.5, 30])
        #expect(first.load == 97)
        #expect(!first.isQuiet)
        #expect(
            CoordinatorFigures(coordinator: first).counts.map(\.value) == [2, 3, 1, 2, 90])
        #expect(rows["thr_b"]?.archivedWorkers == 7)
        #expect(rows["thr_b"]?.isQuiet == true)
        #expect(rows["thr_c"]?.difficulty == nil)
    }

    /// Whatever there's to say of them, and none is wider than the list.
    @Test func allRowsOfAGroupAreAsTall() {
        let model = AppModel(
            defaults: UserDefaults(suiteName: "CoordinatorTests")!,
            credentials: CredentialStore(service: "CoordinatorTests"))
        func size(
            _ headline: String?, workers: Int = 0, entries: [Attention.Entry]? = nil,
            text: DynamicTypeSize = .large
        ) -> CGSize {
            let row = CoordinatorRow(
                family: Self.family("shop"),
                coordinator: Coordinator(
                    id: "shop", headline: headline, openQuestions: 0, openThreads: workers),
                entries: entries)
            return UIHostingController(rootView: row.environment(model).dynamicTypeSize(text))
                .sizeThatFits(in: CGSize(width: 280, height: 1000))
        }
        let long = "Waits for a color, and for the two pull requests that came in this morning"
        for text in [DynamicTypeSize.large, .accessibility3] {
            let working = size("Waits", text: text)
            #expect(working.width <= 280)
            #expect(size(long, workers: 26, text: text) == working)
            #expect(size(nil, text: text) == working)
            let asking = size(nil, entries: [Self.entry(.question, "Which?")], text: text)
            #expect(asking.height > working.height)
            #expect(
                size(nil, entries: [Self.entry(.loose, long), Self.entry(.loose, long)], text: text)
                    == asking)
        }
    }

    private static func entry(_ kind: Attention.Entry.Kind, _ text: String) -> Attention.Entry {
        Attention.Entry(
            id: text, kind: kind, threadID: "shop", projectID: "p", title: "", since: .distantPast,
            text: text)
    }

    private static func family(_ id: String, _ state: ThreadSummary.State = .idle) -> ThreadFamily {
        ThreadFamily(
            ThreadSummary(
                id: id, projectID: "p", projectName: "Shop", title: "Webshop Coordinator", state: state,
                isUnread: false, isPinned: false, updatedAt: .distantPast))
    }

    @Test func groupsThemByWhoIsNext() {
        func coordinator(_ id: String, workers: Int = 0, issues: Int = 0) -> Coordinator {
            Coordinator(
                id: id, headline: nil, openQuestions: 0, openThreads: workers,
                metrics: .init(open: 0, draft: 0, failing: 0, issues: issues))
        }
        let coordinators = [
            coordinator("quiet"), coordinator("issues", issues: 2), coordinator("workers", workers: 1),
            coordinator("asks", workers: 3, issues: 9), coordinator("works"),
        ]
        let families = coordinators.map { Self.family($0.id, $0.id == "works" ? .running : .idle) }
        let groups = CoordinatorGroups(
            families + [Self.family("gone")], Dictionary(uniqueKeysWithValues: coordinators.map { ($0.id, $0) }),
            signs: ["asks": .loose])
        #expect(groups.forYou.map(\.id) == ["asks"])
        #expect(groups.atWork.map(\.id) == ["workers", "works"])
        #expect(groups.waiting.map(\.id) == ["issues"])
        #expect(groups.quiet.map(\.id) == ["quiet", "gone"])
        #expect(groups.sections == [[1], [1, 1], [1], [2]])
        #expect(groups.sections.joined().reduce(0, +) == groups.all.count)
        #expect(CoordinatorGroups([], [:], signs: [:]).sections.isEmpty)
    }

    @Test func countsEachPullRequestOnceInAName() {
        let coordinator = Coordinator(
            id: "a", headline: nil, openQuestions: 1, openThreads: 0,
            metrics: .init(open: 3, draft: 1, failing: 2, issues: 0))
        #expect(CoordinatorFigures(coordinator: coordinator).brief.map(\.value) == [2, 2])
    }

    @Test func findsWhatManyNamesBeginWith() {
        #expect(["garden-a", "garden-b", "garden-c", "garden-d", "lamp-shop", "Attic"].commonBeginning == "garden-")
        #expect(["lamp-a", "lamp-b", "lamp-c", "Attic"].commonBeginning.isEmpty)
        #expect([String]().commonBeginning.isEmpty)
    }
}
