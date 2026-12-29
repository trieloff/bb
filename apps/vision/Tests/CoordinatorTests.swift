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
    @Test func allRowsAreAsTall() {
        let model = AppModel(
            defaults: UserDefaults(suiteName: "CoordinatorTests")!,
            credentials: CredentialStore(service: "CoordinatorTests"))
        func size(
            _ headline: String?, metrics: Coordinator.Metrics? = nil, water: Double = 0,
            sign: Attention.Entry.Kind? = nil, members: Int = 0, text: DynamicTypeSize = .large
        ) -> CGSize {
            func family(_ id: String) -> ThreadFamily {
                ThreadFamily(
                    ThreadSummary(
                        id: id, projectID: "p", projectName: "Shop", title: "Webshop Coordinator",
                        state: .idle, isUnread: false, isPinned: false, updatedAt: .distantPast))
            }
            var first = family("shop")
            first.members = (0..<members).map { family("\($0)") }
            let row = CoordinatorRow(
                row: ThreadListRow(family: first, depth: 0, isOpen: false),
                coordinator: Coordinator(
                    id: "shop", headline: headline, openQuestions: 0, openThreads: 0, metrics: metrics),
                water: { WaterPictures.Row(image: nil, height: water, spoken: nil) }, sign: sign, onFold: {}
            )
            return UIHostingController(rootView: row.environment(model).dynamicTypeSize(text))
                .sizeThatFits(in: CGSize(width: 280, height: 1000))
        }
        let crowded = Coordinator.Metrics(open: 60, draft: 10, failing: 19, issues: 630)
        let least = size(nil)
        #expect(least.width <= 280)
        #expect(size("Waits", water: 25) == least)
        #expect(size("Waits for a color, and for the two pull requests that came in", metrics: crowded) == least)
        #expect(size("Waits", metrics: crowded, water: 25, sign: .question, members: 3) == least)
        // Rounding may add a pixel, which nobody sees. A line more is far more than that.
        let pixel = 1 / UITraitCollection.current.displayScale
        let (bare, full) = (
            size("Waits", text: .accessibility3),
            size("Waits", metrics: crowded, members: 3, text: .accessibility3))
        #expect(bare.width == full.width && abs(bare.height - full.height) <= pixel, "\(bare), \(full)")
    }
}
