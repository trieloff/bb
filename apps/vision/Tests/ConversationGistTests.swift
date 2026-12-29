import Foundation
import Observation
import Synchronization
import Testing

@testable import BBVision

/// What a conversation keeps of its messages for the details and the header.
@MainActor
struct ConversationGistTests {
    private let conversation: Conversation

    init() {
        let model = AppModel(
            defaults: UserDefaults(suiteName: "ConversationGistTests")!,
            credentials: CredentialStore(service: "ConversationGistTests"))
        let profile = ServerProfile(
            id: "p", label: "P", serverURL: URL(string: "http://127.0.0.1:9")!, mode: .direct)
        conversation = Conversation(threadID: "thr_a", projectID: nil, session: model.session(for: profile))
    }

    private func answer(_ id: String, _ text: String, isLive: Bool = false) -> String {
        #"""
        {"kind":"answer","id":"\#(id)","startedAt":1,"text":"\#(text)",
         "attachments":{"images":[],"files":[]},"isLive":\#(isLive),"messageSeq":1,"seqEnd":1}
        """#
    }

    private func show(_ order: [String]?, _ rows: String...) throws {
        let ids = try order.map { String(decoding: try JSONEncoder().encode($0), as: UTF8.self) }
        let json = """
            {"order":\(ids ?? "null"),"rows":[\(rows.joined(separator: ","))],
             "working":null,"hasOlder":false,"requests":[]}
            """
        conversation.show(try JSONDecoder().decode(TimelineEngine.Update.self, from: Data(json.utf8)))
    }

    @Test func leavesItAloneWhileAnotherRowGrows() throws {
        try show(
            ["a", "b"], answer("a", "![Lamp](/lamp.png) at https://a.example.com/x"),
            answer("b", "I", isLive: true))
        #expect(conversation.showpieces.map(\.title) == ["Lamp"])
        #expect(conversation.serverTraces.hosts == ["a.example.com"])
        let isNew = Mutex(false)
        withObservationTracking {
            _ = (conversation.showpieces, conversation.serverTraces)
        } onChange: {
            isNew.withLock { $0 = true }
        }
        try show(nil, answer("b", "I look at https://b.exam", isLive: true))
        try show(["a", "b", "c"], answer("c", "Hi"))
        #expect(!isNew.withLock { $0 })
        try show(nil, answer("b", "I look at https://b.example.com"))
        #expect(isNew.withLock { $0 })
        #expect(conversation.serverTraces.hosts == ["a.example.com", "b.example.com"])
    }

    @Test func goesAlongWithTheRows() throws {
        try show(
            ["a", "b"], answer("a", "![Lamp](/lamp.png)"),
            answer("b", "![Vase](/vase.png) https://b.example.com"))
        #expect(conversation.showpieces.map(\.title) == ["Vase", "Lamp"])
        #expect(conversation.showpieces.map(\.entryID) == ["b", "a"])
        try show(["a"])
        #expect(conversation.showpieces.map(\.title) == ["Lamp"] && conversation.serverTraces.isEmpty)
    }
}
