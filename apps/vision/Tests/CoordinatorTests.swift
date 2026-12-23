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
    }

    @Test func plotsSlowerWorkHigher() {
        #expect(ResolutionSparkline.position(100) < ResolutionSparkline.position(1))
        #expect(ResolutionSparkline.position(1) < ResolutionSparkline.position(0.1))
        #expect(ResolutionSparkline.position(5000) == ResolutionSparkline.position(100))
    }
}
