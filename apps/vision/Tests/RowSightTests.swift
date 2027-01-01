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
        let conversation = conversation("thr_folds")
        let words = String(repeating: "The lamp stays lit until the last boat is back. ", count: 60)
        let json = """
            {"order":["a"],"rows":[{"kind":"user","id":"a","startedAt":1,"text":"\(words)","mentions":[],
              "attachments":{"images":[],"files":[]},"label":null,"isPending":false,"isEditable":false,
              "messageSeq":1}],"working":null,"hasOlder":false,"requests":[]}
            """
        conversation.show(try JSONDecoder().decode(TimelineEngine.Update.self, from: Data(json.utf8)))
        let entry = try #require(conversation.entries.first)

        let sight = sight(of: conversation)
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
        #expect(await soon { place.height == guess + 10 }, "It's \(place.height ?? 0) high")
    }

    // MARK: - What a step costs

    private func conversation(_ id: String) -> Conversation {
        let model = AppModel(
            defaults: UserDefaults(suiteName: "RowSightTests")!,
            credentials: CredentialStore(service: "RowSightTests"))
        let profile = ServerProfile(
            id: "p", label: "P", serverURL: URL(string: "http://127.0.0.1:9")!, mode: .direct)
        return Conversation(threadID: id, projectID: nil, session: model.session(for: profile))
    }

    private func show(_ rows: Range<Int>, in conversation: Conversation) throws {
        let ids = rows.map { "\"row-\($0)\"" }.joined(separator: ",")
        let words = rows.map {
            """
            {"kind":"answer","id":"row-\($0)","startedAt":1,"text":"The boat is back.",
             "attachments":{"images":[],"files":[]},"isLive":false,"messageSeq":\($0),"seqEnd":1}
            """
        }
        let json = """
            {"order":[\(ids)],"rows":[\(words.joined(separator: ","))],"working":null,"hasOlder":true,"requests":[]}
            """
        conversation.show(try JSONDecoder().decode(TimelineEngine.Update.self, from: Data(json.utf8)))
    }

    private func sight(of conversation: Conversation) -> RowSight {
        let sight = RowSight()
        sight.conversation = conversation
        sight.fit(.init(ThreadColumn(in: 390), .large))
        return sight
    }

    private func scroll(at y: Double) -> UIScrollView {
        let scroll = UIScrollView(frame: CGRect(x: 0, y: 0, width: 390, height: 600))
        scroll.contentSize.height = 90_000
        scroll.contentOffset.y = y
        return scroll
    }

    /// SwiftUI goes through the whole thread for each change it's told of in a scroll.
    @Test func makesAllOfAStepInOneChange() throws {
        let conversation = conversation("thr_step")
        try show(0..<300, in: conversation)
        let sight = sight(of: conversation)
        let places = conversation.entries.map { sight.place(of: $0, isGuess: true) }
        @MainActor final class Told { var made: [Int] = [] }
        let told = Told()
        withObservationTracking {
            _ = sight.steps.last
        } onChange: {
            MainActor.assumeIsolated { told.made.append(places.count(where: \.isMade)) }
        }
        sight.moved(scroll(at: 4000), byPerson: true)
        let made = places.count(where: \.isMade)
        #expect(made > 5 && told.made == [made], "It told of \(told.made), and \(made) are made")
    }

    @Test func goesThroughAllOnlyOnceSomethingChanged() throws {
        let conversation = conversation("thr_through")
        try show(0..<300, in: conversation)
        let sight = sight(of: conversation)
        let places = conversation.entries.map { sight.place(of: $0, isGuess: true) }
        let scroll = scroll(at: 4000)
        sight.moved(scroll, byPerson: true)
        let before = sight.measurings
        for y in stride(from: 4000.0, to: 4100, by: 10) {
            scroll.contentOffset.y = y
            sight.moved(scroll, byPerson: true)
            #expect(sight.entry(at: y) != nil)
        }
        #expect(sight.measurings == before)
        // Others that come in are noticed.
        let (id, _) = try #require(sight.entry(at: 4000))
        try show(-20..<300, in: conversation)
        for entry in conversation.entries { _ = sight.place(of: entry, isGuess: true) }
        let other = try #require(sight.entry(at: 4000)).id
        #expect(other != id)
        #expect(places.count == 300)
    }

    /// Something else may get another height just before, and the person was thrown back by all of
    /// the page.
    @Test func goesDownByWhatCameInAboveOnceThatHasItsRoom() throws {
        let conversation = conversation("thr_above")
        try show(0..<60, in: conversation)
        let sight = sight(of: conversation)
        for entry in conversation.entries { _ = sight.place(of: entry, isGuess: true) }
        #expect(sight.takeRise(in: 30) == 0)
        try show(-40..<60, in: conversation)
        let places = conversation.entries.map { sight.place(of: $0, isGuess: true) }
        #expect(sight.takeRise(in: 30) == 0)
        // Nothing is made meanwhile, as it would be what's that far down in a moment.
        sight.moved(scroll(at: 1500), byPerson: true)
        #expect(places.count(where: \.isMade) == 0)
        let rise = sight.takeRise(in: 9000)
        #expect(rise > 40 * 20)
        #expect(sight.takeRise(in: 9000) == 0)
        // And back when they go.
        try show(0..<60, in: conversation)
        #expect(abs(sight.takeRise(in: -9000) + rise) < 1)
    }

    /// What's unfolded in it later would lie over the next one.
    @Test func tellsOfARoomThatGoesWhenItFitted() async throws {
        let conversation = conversation("thr_fitted")
        try show(0..<400, in: conversation)
        let sight = sight(of: conversation)
        let places = conversation.entries.map { sight.place(of: $0, isGuess: true) }
        let scroll = scroll(at: 8000)
        sight.look(at: scroll)
        #expect(await soon { places.last?.room != nil })
        let place = try #require(places.last)
        sight.note(try #require(conversation.entries.last), height: try #require(place.height))
        let before = sight.steps.last
        scroll.contentOffset.y = places.reduce(0) { $0 + ($1.height ?? 0) }
        #expect(await soon { place.room == nil })
        #expect(sight.steps.last.settlings == before.settlings + 1)
    }

    /// The end is there for whoever goes there, and older entries before one is at the first.
    @Test func keepsTheEndAndAsksForOlderOnesInTime() async throws {
        let conversation = conversation("thr_ends")
        try show(0..<400, in: conversation)
        let sight = sight(of: conversation)
        let places = conversation.entries.map { sight.place(of: $0, isGuess: true) }
        let scroll = scroll(at: 8000)
        sight.look(at: scroll)
        #expect(!sight.start.isNear)
        #expect(await soon { places.last?.isMade == true })
        sight.moved(scroll, byPerson: true)
        #expect(!sight.start.isNear)
        scroll.contentOffset.y = 2000
        sight.moved(scroll, byPerson: true)
        #expect(sight.start.isNear)
        #expect(places.last?.isMade == true)
    }
}
