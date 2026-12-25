import Foundation
import Testing

@testable import BBVision

@MainActor
struct PageConversationTests {
    private final class Log { var calls: [String] = [] }
    private let log = Log()
    private let conversation = PageConversation()

    init() {
        let model = AppModel(
            defaults: UserDefaults(suiteName: "PageConversationTests")!,
            credentials: CredentialStore(service: "PageConversationTests"))
        let session = model.session(
            for: ServerProfile(
                id: "p", label: "P", serverURL: URL(string: "http://127.0.0.1:9")!, mode: .direct))
        let log = log
        conversation.page = { log.calls.append("\($0) \($1.map { "\($0)" }.joined())") }
        conversation.make = {
            Conversation(threadID: $0.threadID, projectID: $0.projectID, session: session)
        }
    }

    private func thread(_ id: String) -> ThreadReference {
        ThreadReference(profileID: "p", threadID: id, projectID: nil)
    }

    private func show(_ id: String) { conversation.show(thread(id)) }

    @Test func goesBackToAThreadAsItWas() {
        show("thr_a")
        let first = conversation.current
        #expect(first?.threadID == "thr_a")
        show("thr_b")
        #expect(conversation.current?.threadID == "thr_b")
        show("thr_a")
        #expect(conversation.current === first)
    }

    @Test func leavesAThreadItCannotLoadToThePage() throws {
        show("thr_a")
        conversation.giveUp(on: try #require(conversation.current))
        #expect(conversation.current == nil)
        #expect(conversation.of(thread("thr_a")) == nil)
        #expect(log.calls == ["take true", "take false"])
        // It's another try the next time.
        show("thr_b")
        show("thr_a")
        #expect(conversation.current?.threadID == "thr_a")
    }

    @Test func keepsTheOneOnShowWhileOthersAreLookedAt() {
        show("thr_a")
        let first = conversation.current
        for index in 0..<9 { _ = conversation.of(thread("thr_\(index)")) }
        #expect(conversation.of(thread("thr_a")) === first)
    }

    @Test func knowsWhatOfThePageLiesOverItsMessages() {
        let state = PageConversation.State(
            threadID: "thr_a", frame: .init(x: 10, y: 20, width: 100, height: 200),
            covers: [.init(x: 60, y: 20, width: 50, height: 50)], color: nil)
        conversation.receive(state, scale: 2)
        #expect(conversation.covers(hasPanel: false).isEmpty)
        show("thr_a")
        #expect(
            conversation.covers(hasPanel: false) == [CGRect(x: 120, y: 40, width: 100, height: 100)])
        #expect(conversation.covers(hasPanel: true).last?.minX == 220)
        conversation.receive(nil, scale: 2)
        #expect(conversation.covers(hasPanel: true).isEmpty)
    }
}
