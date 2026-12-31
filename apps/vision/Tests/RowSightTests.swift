import SwiftUI
import Testing
import UIKit

@testable import BBVision

@MainActor
struct RowSightTests {
    /// Keeps the main thread busy for longer than a height has to stay the same.
    private func holdUp() { Thread.sleep(forTimeInterval: 0.2) }

    /// What's long folds a step after it was laid out. With the Mac busy just then, the thread
    /// took it for as high as all of it, and was too long until somebody came by.
    @Test func waitsForWhatIsLongToFold() async throws {
        let model = AppModel(
            defaults: UserDefaults(suiteName: "RowSightTests")!,
            credentials: CredentialStore(service: "RowSightTests"))
        let profile = ServerProfile(
            id: "p", label: "P", serverURL: URL(string: "http://127.0.0.1:9")!, mode: .direct)
        let conversation = Conversation(
            threadID: "thr_folds", projectID: nil, session: model.session(for: profile))
        let words = String(repeating: "The lamp stays lit until the last boat is back. ", count: 60)
        let json = """
            {"order":["a"],"rows":[{"kind":"user","id":"a","startedAt":1,"text":"\(words)","mentions":[],
              "attachments":{"images":[],"files":[]},"label":null,"isPending":false,"isEditable":false,
              "messageSeq":1}],"working":null,"hasOlder":false,"requests":[]}
            """
        conversation.show(try JSONDecoder().decode(TimelineEngine.Update.self, from: Data(json.utf8)))
        let entry = try #require(conversation.entries.first)

        let sight = RowSight()
        sight.conversation = conversation
        sight.fit(.init(ThreadColumn(in: 390), .large))
        let place = sight.place(of: entry, isGuess: true)
        let guess = try #require(place.height)
        // Far below it, so it's made only to learn how high it is.
        let scroll = UIScrollView(frame: CGRect(x: 0, y: 0, width: 390, height: 600))
        scroll.contentSize.height = 9000
        scroll.contentOffset.y = 8000
        sight.look(at: scroll)
        #expect(await soon { place.isMade && place.room != nil })

        sight.note(entry, height: guess + 900)
        // Nothing is laid out meanwhile.
        holdUp()
        sight.look(at: scroll)
        #expect(place.isMade && place.height == guess, "It takes it for \(place.height ?? 0) high")
        sight.note(entry, height: guess + 10)
        #expect(await soon { !place.isMade && place.height == guess + 10 }, "It's \(place.height ?? 0) high")
    }
}
