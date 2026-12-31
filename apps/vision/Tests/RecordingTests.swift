import AVFoundation
import SwiftUI
import Testing
import UIKit

@testable import BBVision

/// Sound files that nobody recorded.
enum SampleSound {
    /// - Parameter parts: how loud each second of it is, from 0 to 1.
    static func make(_ parts: [Float], named name: String = "sample.wav") throws -> URL {
        let folder = URL.temporaryDirectory.appending(path: "sounds/\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: name)
        let rate = 8_000.0
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1))
        let file = try AVAudioFile(
            forWriting: url,
            settings: [
                AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: rate, AVNumberOfChannelsKey: 1,
                AVLinearPCMBitDepthKey: 16,
            ])
        let count = AVAudioFrameCount(rate)
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: count))
        buffer.frameLength = count
        let samples = try #require(buffer.floatChannelData)[0]
        for part in parts {
            for index in 0..<Int(count) { samples[index] = part * sin(Float(index) * 0.35) }
            try file.write(from: buffer)
        }
        return url
    }
}

/// One has the sound at a time, so they wait for each other.
@MainActor
@Suite(.serialized)
struct RecordingTests {
    private func players(_ text: MessageText) -> [[String]] {
        text.blocks.compactMap { if case .recordings(let all) = $0 { all.map(\.name) } else { nil } }
    }

    @Test func playsWhatStandsAlone() {
        let text = MessageText(
            """
            Please judge the voice yourself:
            - [Plain answer](/Users/demo/results/p04.answer.wav)
            - **[After a tool call](/Users/demo/results/t03.answer.WAV)**

            [Third](https://example.com/third.mp3?take=2)

            https://example.com/the%20tide.flac
            """)
        // A list of nothing else has no marks, and those below it belong to it.
        #expect(players(text) == [["Plain answer", "After a tool call", "Third", "the tide"]])
        #expect(text.linkedRecordings.isEmpty && text.links.isEmpty)
        #expect(text.plain.contains("After a tool call"))
    }

    @Test func keepsNumbers() {
        let text = MessageText("1. [One](/a/one.m4a)\n2. [Two](/a/two.m4a)")
        guard case .list(let items) = text.blocks.first else { return #expect(Bool(false), "\(text.blocks)") }
        #expect(items.map(\.marker) == [.number(1), .number(2)])
        #expect(items.map(\.blocks).allSatisfy { if case .recordings = $0[0] { true } else { false } })
    }

    @Test func leavesLinksAmongWords() {
        let text = MessageText(
            """
            The voice in [the first](/a/one.wav) is calmer than in [the second](/a/two.caf).

            | Take | Sound |
            | --- | --- |
            | 3 | [Third](/a/three.aiff) |

            [Shown](/a/shown.mp3)

            It's [this one](/a/shown.mp3), and [the first](/a/one.wav) again.
            """)
        #expect(players(text) == [["Shown"]])
        #expect(text.linkedRecordings.map(\.name) == ["the first", "the second", "Third"])
    }

    @Test(arguments: [
        "[Old](/a/one.ogg)", "[Notes](/a/one.wav.txt)", "[Near](results/one.wav)", "[Line](/a/one.wav:12)",
        "[Page](https://example.com/play?file=one.wav)", "`/a/one.wav`", "[Film](/a/one.mp4)",
    ])
    func leavesOthers(_ source: String) {
        let text = MessageText(source)
        #expect(players(text).isEmpty && text.linkedRecordings.isEmpty)
        // A card or a file has no players.
        #expect(players(MessageText(surface: "[One](/a/one.wav)")).isEmpty)
        #expect(players(MessageText(file: "[One](/a/one.wav)") { $0 }).isEmpty)
    }

    @Test func takesAttachments() {
        let files = [("memo-17-ab.m4a", "Voice memo 3.m4a"), ("notes-17-ab.pdf", "notes.pdf")]
            .map { TimelineAttachments.File(path: $0.0, name: $0.1, sizeBytes: 9) }
        #expect(files.map { Recording($0)?.name } == ["Voice memo 3", nil])
        #expect(files.map(\.isPlain) == [false, true])
    }

    @Test func saysWhatItIs() throws {
        let link = try #require(URL(string: "/a/one.wav"))
        let recording = try #require(Recording(link, words: "Plain answer"))
        #expect(recording.spoken(seconds: 12.3) == "Recording, Plain answer, 12 seconds")
        #expect(recording.spoken(seconds: 0.2) == "Recording, Plain answer, 1 second")
        #expect(recording.spoken(seconds: nil) == "Recording, Plain answer")
    }

    @Test func readsHowLoudItIs() async throws {
        let wave = try #require(await Wave.read(SampleSound.make([0.8, 0, 0.2, 0.8])))
        #expect(abs(wave.seconds - 4) < 0.01)
        let bars = wave.bars(8)
        #expect(bars.count == 8 && bars[0] > 0.98 && bars[2] < 0.02 && bars[3] < 0.02 && bars[7] > 0.98)
        #expect(bars[4] > 0.2 && bars[4] < 0.6)
        // More bars than it was measured in, and hardly any room.
        #expect(wave.bars(500).count == 500 && wave.bars(0).isEmpty)
        // What's nearly silent isn't made to look loud.
        let faint = try #require(await Wave.read(SampleSound.make([0.001])))
        #expect(faint.bars(4).allSatisfy { $0 < 0.3 })
        let words = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).wav")
        try Data("No sound at all".utf8).write(to: words)
        #expect(await Wave.read(words) == nil)
    }

    private final class Film: Heard {
        var isStopped = false
        func giveWay() {
            isStopped = true
            SoundTurn.leave(self)
        }
    }

    @Test func playsOneAtATime() async throws {
        let file = try SampleSound.make([0.5, 0.5, 0.5])
        let player = RecordingPlayer()
        let (one, two) = (
            RecordingPlayer.Piece(threadID: "a", source: "1"), RecordingPlayer.Piece(threadID: "a", source: "2")
        )
        player.go(to: 1, in: one)
        #expect(await player.play(one) { file })
        #expect(player.playing == one && player.time(of: one) >= 1)
        await player.play(two) {
            // Until the next is here, the first one goes on.
            #expect(player.playing == one && player.awaited == two)
            return file
        }
        #expect(player.playing == two && player.awaited == nil)
        #expect(player.time(of: one) >= 1)
        // A film stops it, and it stops a film.
        let film = Film()
        SoundTurn.take(for: film, .moviePlayback, isSilent: true)
        #expect(player.playing == nil && !film.isStopped)
        await player.play(two) { file }
        #expect(film.isStopped && player.playing == two)
        player.leave("a")
        #expect(player.playing == nil && player.time(of: one) == 0)
    }

    /// Whoever left, or began to talk, doesn't hear what comes late.
    @Test func staysSilentAfterwards() async throws {
        let file = try SampleSound.make([0.5])
        let player = RecordingPlayer()
        let piece = RecordingPlayer.Piece(threadID: "a", source: "1")
        await player.play(piece) {
            player.leave("a")
            return file
        }
        #expect(player.playing == nil && player.awaited == nil)
        await player.play(piece) {
            player.giveWay()
            return file
        }
        #expect(player.playing == nil && player.awaited == nil)
        // Somebody dictates while it's still on its way.
        let shared = RecordingPlayer.shared
        await shared.play(piece) {
            SoundTurn.clear()
            return file
        }
        #expect(shared.playing == nil && shared.awaited == nil)
    }

    @Test(arguments: [DynamicTypeSize.large, .accessibility5]) func guessesItsHeight(_ size: DynamicTypeSize) throws {
        let model = AppModel(
            defaults: try #require(UserDefaults(suiteName: "RecordingTests")),
            credentials: CredentialStore(service: "RecordingTests"))
        let profile = ServerProfile(
            id: "p", label: "P", serverURL: try #require(URL(string: "http://127.0.0.1:9")), mode: .direct)
        let conversation = Conversation(threadID: "thr_a", projectID: nil, session: model.session(for: profile))
        var column = ThreadColumn()
        column.width = 360
        let row = TimelineRow.answer(
            Answer(
                id: "a", startedAt: 0, messageSeq: 1, seqEnd: 1,
                text: MessageText("- [Plain answer](/a/one.wav)\n- [Answer after a tool call](/a/two.wav)"),
                attachments: TimelineAttachments(images: [], files: []), isLive: false))
        let host = UIHostingController(
            rootView: TimelineRowView(row: row).environment(conversation).environment(model)
                .environment(\.threadColumn, column).environment(\.dynamicTypeSize, size))
        let height = host.sizeThatFits(in: CGSize(width: 360, height: 5_000)).height
        let guess = RowRuler(.init(column, size)).height(of: row)
        #expect(abs(height - guess) < 6, "\(height), but guessed \(guess)")
    }
}
