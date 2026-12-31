import Foundation
import Testing

@testable import BBVision

/// Recordings on decision cards, as bb-decisions gives them.
@MainActor
struct CardRecordingTests {
    static func question(_ context: String = "[]", _ options: String = "[]") throws -> Attention.Entry {
        let answer = """
            {"entries":[{"id":"a","kind":"question","threadId":"t","projectId":"p","title":"Lamps",
              "since":1000,"text":"Which sound?","contextImages":\(context),"options":\(options),
              "recommended":"Door","multiSelect":false,"allowsText":true,
              "waiting":0,"source":{"type":"card","itemId":"q0"}}],
             "held":[],"coordinators":{"total":1,"working":0}}
            """
        return try #require(try JSONDecoder().decode(Attention.self, from: Data(answer.utf8)).entries.first)
    }

    static func option(_ name: String, _ image: String?, _ kind: String? = nil, _ seconds: Double? = nil) -> String {
        let values = [image.map { #""\#($0)""# }, kind.map { #""\#($0)""# }, seconds.map { "\($0)" }].map { $0 ?? "null" }
        return #"{"value":"\#(name)","label":"\#(name)","image":\#(values[0]),"kind":\#(values[1]),"seconds":\#(values[2])}"#
    }

    private static let sounds = "[\(option("Two glasses", "/a/1.wav", "recording", 5.2)),\(option("Door", "/a/2.m4a", "recording"))]"

    @Test func readsWhatAQuestionIsAbout() throws {
        let entry = try Self.question(
            """
            [{"image":"/a/list.png","size":null,"kind":"image"},
             {"image":"/a/Two glasses.m4a","size":null,"kind":"recording","name":"Two glasses","seconds":5.2},
             {"image":"https://example.com/the%20tide.mp3?take=2","size":null,"kind":"recording","seconds":null}]
            """)
        let question = try #require(entry.questionRecordings)
        #expect(question.pictured == [0] && question.recordings == [1, 2])
        #expect(entry.questionPictures == question)
        let items = question.recordings.compactMap { ThreadBoard.item($0, of: question) }
        #expect(items.map(\.title) == ["Two glasses", "the tide"] && items.map(\.seconds) == [5.2, nil])
        // The server knows them by their places among all.
        #expect(items.map(\.place) == [.context(1), .context(2)])
        #expect(!entry.hasRecordings && !entry.hasPictures)

        let alone = try Self.question(#"[{"image":"/a/1.wav","kind":"recording","name":"One","seconds":1}]"#)
        #expect(alone.questionPictures == nil && alone.questionRecordings != nil)
    }

    @Test func hasRecordingsAsAnswers() throws {
        let entry = try Self.question("[]", Self.sounds)
        #expect(entry.hasRecordings && !entry.hasPictures && entry.pictured.isEmpty && entry.plainChoices.isEmpty)
        #expect(ThreadBoard.item(0, of: entry)?.seconds == 5.2)
        // Elsewhere they're words, and no picture that's missing.
        #expect(entry.choices.map(\.title) == ["Two glasses", "Door"] && entry.choices.allSatisfy { $0.picture == nil })
        #expect(entry.choices.map(\.isMain) == [false, true])
    }

    @Test func keepsEachKindOfAnswerTogether() throws {
        let options = [
            Self.option("Two glasses", "/a/1.wav", "recording"), Self.option("Lamp", "/a/1.png", "image"),
            Self.option("Neither", nil),
        ]
        let entry = try Self.question("[]", "[\(options.joined(separator: ","))]")
        #expect(entry.hasRecordings && entry.hasPictures)
        #expect(entry.pictured == [1] && entry.plainChoices.map(\.id) == ["Neither"])
        // Without recordings the last stays among the pictures.
        let pictures = try Self.question("[]", "[\(options.dropFirst().joined(separator: ","))]")
        #expect(pictures.pictured == [0, 1] && pictures.plainChoices.isEmpty)
    }

    /// The card in the thread only has addresses, until the queue says more.
    @Test func hasTheSameInItsThread() throws {
        let answer = """
            {"ok":true,"result":{"cards":[{"threadId":"t","projectId":"p","title":"Lamps","at":1000,
              "summary":"One left","items":[{"id":"q0","kind":"question","text":"Which sound?",
              "options":["Two glasses","Door"],"images":["/a/1.wav","/a/2.m4a"],"state":"open"}]}]}}
            """
        let card = try #require(try DecisionsAnswer.inbox(Data(answer.utf8)).cards.first)
        #expect(card.entry(for: card.items[0]).hasRecordings)
        let entry = try Self.question("[]", Self.sounds)
        let told = card.telling([entry])
        #expect(ThreadBoard.item(0, of: told.entry(for: told.items[0])) == ThreadBoard.item(0, of: entry))
    }

    @Test func tellsItsFile() {
        #expect(Showing(onCard: "/a/One.WAV") == .recording && Showing(onCard: "/a/one.mp4") == .film)
        #expect(Showing(onCard: "/a/one.ogg") == .picture)
        // In a message it's no picture to show.
        #expect(Showing.told(by: "/a/one.wav") == nil)
        #expect(Showing.recording.ending(of: "/a/one.caf", type: "audio/mpeg", start: Data()) == "caf")
        #expect(Showing.recording.ending(of: "https://example.com/7", type: "audio/x-caf", start: Data()) == "caf")
    }

    @Test func passesOnTheirNames() throws {
        let entry = try Self.question(
            #"[{"image":"/secret/place/1.wav","kind":"recording","name":"Two glasses","seconds":1}]"#, Self.sounds)
        let parcel = Parcel(entry, on: ThreadBoard())
        #expect(parcel.quote == "Which sound?\n\nRecording: Two glasses\n\n- Two glasses\n- Door (recommended)")
        #expect(parcel.pictures.count == 3)
    }
}

/// These share the one player, so they wait for the others there.
extension RecordingTests {
    @Test func stopsWithItsCard() async throws {
        let file = try SampleSound.make([0.5, 0.5, 0.5])
        let player = RecordingPlayer.shared
        let entry = try CardRecordingTests.question()
        let piece = RecordingPlayer.Piece(threadID: "t", itemID: "q0", source: "1")
        await player.play(piece) { file }
        player.leave("t", itemID: "q1")
        #expect(player.playing == piece, "Another question of the card was left")
        player.leave("t", itemID: "q0")
        #expect(player.playing == nil && player.time(of: piece) == 0)

        // An answer stops it, wherever it's given.
        let board = ThreadBoard()
        await player.play(piece) { file }
        _ = await board.answer(entry.pick(["Door"]), to: entry, saying: "")
        #expect(player.playing == nil)
        await player.play(piece) { file }
        let item = DecisionInbox.Card.Item(id: "q0", kind: .question, text: "Which sound?", state: .open)
        _ = await board.decide(.act(.answer("Door"), on: item, of: "t"))
        #expect(player.playing == nil)

        // Those in the thread itself go on, but nothing does once the thread is left.
        let other = RecordingPlayer.Piece(threadID: "t", source: "1")
        await player.play(other) { file }
        player.leave("t", itemID: "q0")
        #expect(player.playing == other)
        await player.play(piece) { file }
        player.leave("t")
        #expect(player.playing == nil)
    }
}
