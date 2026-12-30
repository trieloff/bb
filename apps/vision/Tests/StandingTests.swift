import Foundation
import Testing

@testable import BBVision

struct StandingTests {
    private static let now = Date(timeIntervalSince1970: 1000)

    private func standing(
        _ state: ThreadSummary.State, _ kind: Attention.Entry.Kind? = nil,
        with decisions: Decisions? = Decisions(), archivedAt: Date? = nil
    ) -> ThreadSummary.Standing {
        var thread = ThreadSummary(
            id: "a", projectID: "p", projectName: "Garden", title: "Beds", state: state, isUnread: false,
            isPinned: false, updatedAt: .distantPast)
        thread.archivedAt = archivedAt
        return .init(of: thread, kind.map { ["a": $0] } ?? [:], decisions, at: Self.now)
    }

    @Test func saysWhatWaitsBeforeItsOwnState() {
        let asked = standing(.unread, .question)
        #expect(asked.sign == .init(symbol: Attention.Entry.Kind.question.symbol, shade: .asking))
        #expect(asked.asks && !asked.isNews && asked.word == "Needs you" && asked.spoken == "Question")
        // It was opened, so its own state is that it rests.
        let failed = standing(.idle, .failed)
        #expect(failed.sign?.shade == .alarming && failed.word == "Failed" && failed.spoken == "Failed")
        #expect(!failed.asks)
        let step = standing(.idle, .ready)
        #expect(step.sign != nil && step.word == nil && step.spoken == "Next step" && !step.asks)
    }

    /// Something on its card doesn't mean that the agent has stopped.
    @Test func worksOnWhileItsCardWaits() {
        let working = standing(.running, .question)
        #expect(working.isWorking && working.asks && working.word == nil)
        #expect(working.sign?.symbol == Attention.Entry.Kind.question.symbol)
        #expect(working.spoken == "Question, Working")
    }

    @Test func hasItsOwnStateWithoutThePlugin() {
        #expect(standing(.idle, .question, with: nil) == .init(state: .idle))
        let asks = standing(.needsYou, .question, with: nil)
        #expect(asks.asks && asks.spoken == "Needs you" && asks.sign?.shade == .asking)
        #expect(standing(.failed, with: nil).sign?.shade == .alarming)
        #expect(standing(.idle, with: nil, archivedAt: .now).spoken == "Archived")
    }

    /// Only what waits for the person has a colour of its own, and news is a dot beside the title.
    @Test func leavesTheRestInTheThreadsColour() {
        let working = standing(.running)
        #expect(working.sign != nil && working.sign?.shade == nil && working.waitingSign == nil)
        #expect(standing(.unread).isNews && standing(.unread).sign == nil && standing(.idle).sign == nil)
        let settled = standing(.failed, archivedAt: .now)
        #expect(settled.spoken == "Settled" && settled.sign?.shade == nil && settled.word == nil)
    }

    @Test func isCalmWhileItIsSnoozed() {
        var decisions = Decisions()
        decisions.snoozes["a"] = .init(until: Self.now + 60, since: Self.now - 60)
        #expect(standing(.failed, with: decisions).sign == nil)
        decisions.snoozes["a"] = .init(until: Self.now - 1, since: Self.now - 60)
        #expect(standing(.failed, with: decisions).word == "Failed")
    }

    @Test func givesACoordinatorWhatItsWorkersWaitFor() {
        func entry(_ id: String, _ kind: Attention.Entry.Kind) -> Attention.Entry {
            .init(
                id: id, kind: kind, threadID: id, projectID: "p", title: "",
                coordinator: .init(threadID: "lead", title: ""), since: .distantPast, text: "")
        }
        #expect(
            Attention.firstKinds(of: [entry("one", .failed), entry("two", .question)])
                == ["one": .failed, "two": .question, "lead": .failed])
    }
}
