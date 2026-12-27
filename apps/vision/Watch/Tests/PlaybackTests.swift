import Foundation
import Testing

@testable import BBVisionWatch

struct PlaybackTests {
    @Test func keepsMoreInReserveTheLaterItComes() {
        var play = Playback()
        play.begin("one")
        let pause1 = play.add(length: 0.1, peak: 0.5, at: 10)
        #expect(pause1 == 0.2)
        // On time: it follows what's still playing.
        let pause2 = play.add(length: 0.1, peak: 0.5, at: 10.25)
        #expect(pause2 == 0)
        #expect(play.remaining(at: 10.25).isNearly(0.15))
        // 300 ms late: silence, and more in reserve from now on.
        let pause3 = play.add(length: 0.1, peak: 0.5, at: 10.7)
        #expect(pause3.isNearly(0.5))
        #expect(play.gaps == 1)
        // The next reply may come whenever it likes.
        play.begin("two")
        let pause4 = play.add(length: 0.1, peak: 0.5, at: 20)
        #expect(pause4.isNearly(0.45))
        #expect(play.gaps == 1)
    }

    @Test func neverWaitsForLong() {
        var play = Playback()
        play.begin("one")
        for turn in 0..<9 { _ = play.add(length: 0.1, peak: 0, at: Double(turn) * 5) }
        #expect(play.reserve == 0.8)
    }

    @Test func saysHowMuchOfAReplyWasHeard() throws {
        var play = Playback()
        play.begin("one")
        _ = play.add(length: 1, peak: 0.5, at: 0)
        _ = play.add(length: 1, peak: 0.9, at: 0.1)
        play.begin("two")
        _ = play.add(length: 1, peak: 0.1, at: 0.2)
        #expect(play.level(at: 0.1) == 0)
        #expect(play.level(at: 1.5) == 0.9)
        // The first is still to be heard, though the second came already.
        let stopped = play.stop(at: 1.7)
        let first = try #require(stopped)
        #expect(first.item == "one")
        #expect(first.seconds.isNearly(1.5))
        let again = play.stop(at: 1.7)
        #expect(again == nil)
        #expect(play.level(at: 1.8) == 0)
        // What was heard of an item counts from its beginning.
        play.begin("three")
        for piece in 0..<20 { _ = play.add(length: 0.1, peak: 0.5, at: 5 + Double(piece) * 0.1) }
        let last = play.stop(at: 6.7)
        #expect(try #require(last).seconds.isNearly(1.5))
    }
}

extension Double {
    fileprivate func isNearly(_ other: Double) -> Bool { abs(self - other) < 0.0001 }
}
