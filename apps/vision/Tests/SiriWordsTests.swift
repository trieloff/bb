import Foundation
import Testing

@testable import BBVision

private func entry(_ id: String, _ kind: Attention.Entry.Kind, _ text: String = "Which teal?") -> Attention.Entry {
    Attention.Entry(
        id: id, kind: kind, threadID: "t", projectID: "p", title: "Harbor Coordinator", since: .now, text: text)
}

struct SiriWordsTests {
    @Test func saysHowManyWaitAndTheFirstOfThem() {
        #expect(SiriWords.waiting([]) == "Nothing needs you.")
        #expect(SiriWords.waiting([entry("a", .question)]) == "1 thing waits. Harbor asks: Which teal?")
        let many = (0..<5).map { entry("\($0)", .stuck, "Main fails") }
        let one = "Harbor is stuck: Main fails."
        #expect(SiriWords.waiting(many) == "5 things wait. \(one) \(one) \(one) And 2 more.")
    }

    @Test func asksOnlyWhatOneWordAnswers() throws {
        var question = entry("b", .question)
        // Words of one's own, or several answers, need the app.
        #expect(SiriWords.next(in: [question, entry("a", .secret)]) == nil)
        question.options = ["Light", "Dark"].map { .init(value: $0, label: $0) }
        let (next, choices) = try #require(SiriWords.next(in: [entry("a", .secret), question]))
        #expect(next.id == "b" && choices.map(\.title) == ["Light", "Dark"])
        question.multiSelect = true
        #expect(SiriWords.next(in: [question]) == nil)
    }
}
