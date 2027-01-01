import Foundation
import Testing

@testable import BBVision

/// Judged by numbers, as nobody should hear a test. One after the other, as each would keep a
/// thread while it waits for the sound they share.
@Suite(.serialized)
struct OrbSongTests {
    private static let hum = OrbSong.own.hum()
    private static let tone = OrbSong.own.tone()

    private func steps(_ sound: some Sequence<Float>) -> [Float] {
        zip(sound, sound.dropFirst()).map { abs($1 - $0) }
    }

    @Test func goesOnWithoutASeam() throws {
        let hum = Self.hum
        #expect(Double(hum.count) == OrbSong.loop * OrbSong.rate)
        let most = try #require(steps(hum).max())
        // Neither the sound nor its slope jumps from the end to the beginning.
        let seam = Array(hum.suffix(3) + hum.prefix(3))
        #expect(try #require(steps(seam).max()) <= most)
        let bends = { (sound: [Float]) in zip(sound, zip(sound.dropFirst(), sound.dropFirst(2))).map { abs($0 - 2 * $1.0 + $1.1) } }
        let sharpest = try #require(bends(hum).max())
        #expect(try #require(bends(seam).max()) <= sharpest)
    }

    @Test func isQuietAndShort() {
        let tone = Self.tone
        #expect(Double(tone.count) / OrbSong.rate <= 0.4)
        #expect(tone.first == 0 && tone.last == 0)
        #expect(abs(OrbSong.loudness(Self.hum.map(Double.init)) - OrbSong.humLoudness) < 0.0001)
        #expect(abs(OrbSong.loudness(tone.map(Double.init)) - OrbSong.toneLoudness) < 0.0001)
        // Never still, so that it's no ringing.
        let part = Int(OrbSong.rate / 5)
        let parts = stride(from: 0, to: Self.hum.count, by: part).map { start in
            OrbSong.loudness(Self.hum[start..<start + part].map(Double.init))
        }
        #expect((parts.min() ?? 0) > (parts.max() ?? 1) * 0.2)
    }

    #if os(iOS)
        private func played(_ tape: OrbSongTape, _ seconds: Double) -> [Float] {
            var out = [Float](repeating: 1, count: Int(seconds * OrbSong.rate))
            out.withUnsafeMutableBufferPointer { tape.play(into: $0) }
            return out
        }

        @Test func neverClicks() throws {
            let tape = OrbSongTape()
            // It connects before the sound is there.
            tape.hum()
            #expect(played(tape, 0.1).allSatisfy { $0 == 0 })
            tape.load(hum: Self.hum, tone: Self.tone)
            var heard = played(tape, 1.7)
            #expect(tape.isSounding)
            tape.ring()
            heard += played(tape, 0.1)
            // bb begins to speak, or the person hangs up.
            tape.rest()
            heard += played(tape, OrbSong.goes)
            #expect(!tape.isSounding)
            let usual = try #require(steps(Self.hum).max()) + #require(steps(Self.tone).max())
            #expect(try #require(steps([0] + heard + [0]).max()) <= usual * 1.05)
            #expect(played(tape, 0.1).allSatisfy { $0 == 0 })
        }

        @Test func resolvesIntoTheTone() {
            let tape = OrbSongTape()
            tape.load(hum: Self.hum, tone: Self.tone)
            tape.hum()
            _ = played(tape, 2)
            tape.ring()
            let heard = played(tape, OrbSong.toneLength + 0.1)
            #expect(Array(heard[Int(OrbSong.givesWay * OrbSong.rate) + 1..<Self.tone.count])
                == Array(Self.tone[Int(OrbSong.givesWay * OrbSong.rate) + 1..<Self.tone.count]))
            #expect(!tape.isSounding)
        }
    #endif
}

@MainActor
struct OrbCuesTests {
    private final class Singer: OrbSinger {
        private(set) var log: [String] = []
        func hum() { log.append("hum") }
        func ring() { log.append("ring") }
        func rest() { log.append("rest") }
    }

    private let singer = Singer()
    private let open = OrbCues.Moment.open(isMuted: false, isSpeaking: false)
    private let muted = OrbCues.Moment.open(isMuted: true, isSpeaking: false)
    private let speaking = OrbCues.Moment.open(isMuted: false, isSpeaking: true)

    private func cues(after patience: Duration = .zero) -> OrbCues {
        OrbCues(home: singer, patience: patience, glance: .seconds(600))
    }

    private func hums(_ singer: Singer, _ count: Int = 1) async throws {
        for _ in 0..<2000 where singer.log.count(where: { $0 == "hum" }) < count {
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(singer.log.last == "hum")
    }

    @Test func humsUntilThePersonIsHeard() async throws {
        let cues = cues()
        var rung = 0
        cues.onRing = { rung += 1 }
        cues.follow(.connecting)
        try await hums(singer)
        cues.follow(open)
        cues.follow(muted)
        cues.follow(open)
        #expect(singer.log == ["hum", "ring", "rest"] && rung == 1)
        // The connection broke.
        cues.follow(.connecting)
        try await hums(singer, 2)
        cues.follow(open)
        #expect(singer.log == ["hum", "ring", "rest", "hum", "ring"] && rung == 2)
    }

    @Test func aQuickConnectionOnlyHasTheTone() {
        let cues = cues(after: .seconds(600))
        cues.follow(.connecting)
        cues.follow(open)
        #expect(singer.log == ["ring"])
    }

    @Test func waitsForTheMicrophone() async throws {
        let cues = cues()
        cues.follow(.connecting)
        try await hums(singer)
        cues.follow(muted)
        #expect(singer.log == ["hum", "rest"])
        cues.follow(open)
        #expect(singer.log == ["hum", "rest", "ring"])
    }

    @Test func leavesTheWordToBb() async throws {
        let cues = cues()
        cues.follow(.connecting)
        try await hums(singer)
        cues.follow(speaking)
        cues.follow(open)
        #expect(singer.log == ["hum", "rest"])
        // It begins during the tone.
        cues.follow(.connecting)
        try await hums(singer, 2)
        cues.follow(open)
        cues.follow(speaking)
        #expect(singer.log.suffix(2) == ["ring", "rest"])
    }

    @Test func endsWithTheTalk() async throws {
        let cues = cues()
        cues.follow(.connecting)
        try await hums(singer)
        cues.follow(.none)
        #expect(singer.log == ["hum", "rest"])
        // And before it began.
        let early = self.cues(after: .milliseconds(20))
        early.follow(.connecting)
        early.follow(.none)
        try await Task.sleep(for: .milliseconds(60))
        #expect(singer.log == ["hum", "rest"])
    }

    @Test func goesToWhereTheOrbIs() async throws {
        let cues = cues()
        let orb = Singer()
        cues.follow(.connecting)
        try await hums(singer)
        cues.place = orb
        cues.follow(open)
        #expect(singer.log == ["hum", "rest"] && orb.log == ["hum", "ring"])
    }

    @Test func knowsWhenThePageIsHeard() {
        func moment(_ state: TalkCall.State, muted: Bool = false) -> OrbCues.Moment {
            .init(TalkCall(state: state, muted: muted, needsSettings: false, answers: []))
        }
        #expect(moment(.connecting) == .connecting && moment(.reconnecting, muted: true) == .connecting)
        #expect(moment(.listening) == open && moment(.thinking) == open && moment(.speaking) == speaking)
        #expect(moment(.listening, muted: true) == muted)
        #expect([.idle, .ended, .failed].allSatisfy { moment($0) == .none } && OrbCues.Moment(nil) == .none)
    }
}
