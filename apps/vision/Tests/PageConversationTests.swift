import Foundation
import Testing

@testable import BBVision

@MainActor
struct PageConversationTests {
    private final class Log { var calls: [String] = [] }
    private let log = Log()
    private let conversation = PageConversation(isWanted: true)

    init() {
        let model = AppModel(
            defaults: UserDefaults(suiteName: "PageConversationTests")!,
            credentials: CredentialStore(service: "PageConversationTests"))
        let session = model.session(
            for: ServerProfile(
                id: "p", label: "P", serverURL: URL(string: "http://127.0.0.1:9")!, mode: .direct))
        let log = log
        conversation.page = { log.calls.append("\($0) \($1.map { "\($0)" }.joined())") }
        conversation.make = { Conversation(threadID: $0, projectID: nil, session: session) }
    }

    private func show(_ threadID: String, covers: [PageConversation.State.Frame] = []) {
        conversation.receive(
            .init(
                threadID: threadID, frame: .init(x: 10, y: 20, width: 100, height: 200),
                footer: 50, covers: covers, color: nil),
            scale: 2)
    }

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
        #expect(log.calls == ["take true", "take false"])
        // It's another try the next time.
        show("thr_b")
        show("thr_a")
        #expect(conversation.current?.threadID == "thr_a")
    }

    @Test func goesBackToTheWebPageOnDemand() {
        show("thr_a")
        conversation.want(false)
        #expect(conversation.current == nil)
        #expect(log.calls.last == "take false")
        conversation.want(true)
        #expect(conversation.current?.threadID == "thr_a")
        #expect(log.calls.last == "take true")
    }

    @Test func takesOnlyTheTouchesOnItsMessages() {
        #expect(!conversation.takes(CGPoint(x: 50, y: 100)))
        show("thr_a", covers: [.init(x: 60, y: 20, width: 50, height: 50)])
        #expect(conversation.takes(CGPoint(x: 50, y: 100)))
        #expect(!conversation.takes(CGPoint(x: 10, y: 100)))
        #expect(!conversation.takes(CGPoint(x: 150, y: 100)))
        // The message box is the page's.
        #expect(!conversation.takes(CGPoint(x: 50, y: 350)))
        conversation.receive(nil, scale: 2)
        #expect(!conversation.takes(CGPoint(x: 50, y: 100)))
    }
}
