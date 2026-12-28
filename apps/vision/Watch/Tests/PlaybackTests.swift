import AVFoundation
import Foundation
import Testing

@testable import BBVisionWatch

struct PlaybackTests {
    /// Pieces of 100 ms, each as many seconds late.
    private func reply(_ delays: [Double], at begin: Double, in play: inout Playback) -> [Double] {
        play.begin("reply \(begin)")
        return delays.enumerated().map { turn, delay in
            let time = begin + Double(turn) * 0.1 + delay
            return play.add(length: 0.1, peak: 0.5, at: time, cameAt: time)
        }
    }

    @Test func keepsAsMuchInReserveAsItTakes() {
        var play = Playback(reserve: 0.4)
        let starts = reply([0, 0.1, 0.3, 0], at: 10, in: &play)
        // One follows the other, however unevenly they come.
        #expect(zip(starts, [10.4, 10.5, 10.6, 10.7]).allSatisfy { $0.isNearly($1) })
        #expect(play.takeGaps() == nil)
        // It knows what that took, and tries with a bit less.
        _ = reply([0, 0, 0], at: 20, in: &play)
        #expect(play.reserve.isNearly(0.38))
        _ = reply([0], at: 30, in: &play)
        #expect(play.reserve.isNearly(0.342))
        for turn in 4..<20 { _ = reply([0], at: Double(turn) * 10, in: &play) }
        #expect(play.reserve == 0.2)
    }

    @Test func goesOnSoonAfterAGap() throws {
        var play = Playback(reserve: 0.2)
        let starts = reply([0, 0, 0.6, 0.6], at: 10, in: &play)
        // The second ended at 10.4, the third came at 10.8.
        #expect(starts[2].isNearly(10.9) && starts[3].isNearly(11))
        let taken = play.takeGaps()
        let gaps = try #require(taken)
        #expect(gaps.count == 1 && gaps.seconds.isNearly(0.5))
        #expect(play.takeGaps() == nil)
        let next = reply([0], at: 20, in: &play)
        #expect(next[0].isNearly(20.71))
    }

    /// bb looks something up in the middle of a reply.
    @Test func doesNotTakeAPauseForAGap() {
        var play = Playback(reserve: 0.3)
        let starts = reply([0, 0, 4, 4], at: 10, in: &play)
        #expect(starts[2].isNearly(14.5) && starts[3].isNearly(14.6))
        #expect(play.takeGaps() == nil)
        _ = reply([0], at: 20, in: &play)
        #expect(play.reserve.isNearly(0.27))
    }

    @Test func saysHowMuchOfAReplyWasHeard() throws {
        var play = Playback(reserve: 0.2)
        play.begin("one")
        _ = play.add(length: 1, peak: 0.5, at: 0, cameAt: 100)
        _ = play.add(length: 1, peak: 0.9, at: 0.1, cameAt: 100.1)
        play.begin("two")
        _ = play.add(length: 1, peak: 0.1, at: 0.2, cameAt: 100.2)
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
    }
}

struct VoiceTapeTests {
    private func play(_ tape: VoiceTape, _ count: Int) -> [Float] {
        var out = [Float](repeating: 9, count: count)
        out.withUnsafeMutableBufferPointer { tape.play(into: $0) }
        return out
    }

    /// The largest step from one sample to the next, which is what one hears as a crack.
    private func jump(_ sound: [Float]) -> Float { zip(sound, sound.dropFirst()).map { abs($0 - $1) }.max() ?? 0 }

    @Test func playsEachPieceInItsPlace() {
        let tape = VoiceTape()
        tape.add([Float](repeating: 0.5, count: 2_400), at: 0.1)
        tape.add([Float](repeating: 0.5, count: 2_400), at: 0.2)
        let sound = play(tape, 9_600)
        #expect(sound[..<2_400].allSatisfy { $0 == 0 } && sound[7_200...].allSatisfy { $0 == 0 })
        // In between nothing tells one from the other.
        #expect(sound[2_600..<7_000].allSatisfy { $0 == 0.5 })
        #expect(tape.now == 0.4)
    }

    @Test func neverBreaksOff() {
        let tape = VoiceTape()
        let piece = [Float](repeating: 0.5, count: 2_400)
        tape.add(piece, at: 0)
        // The next one comes while the first has begun to end.
        var sound = play(tape, 2_350)
        tape.add(piece, at: 0.1)
        sound += play(tape, 2_400)
        // Here's none, and then there is again.
        sound += play(tape, 2_400)
        tape.add(piece, at: tape.now)
        sound += play(tape, 1_000)
        tape.cut()
        sound += play(tape, 1_000)
        #expect(jump(sound) < 0.004)
        #expect(sound.contains(0.5) && sound.last == 0)
    }

    /// As it's played on a watch, without a speaker.
    @MainActor
    @Test func isHeardThroughAnEngine() throws {
        let tape = VoiceTape()
        let engine = AVAudioEngine()
        let sent = try #require(AVAudioFormat(standardFormatWithSampleRate: LineFormat.rate, channels: 1))
        let played = try #require(AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2))
        try engine.enableManualRenderingMode(.offline, format: played, maximumFrameCount: 960)
        let voice = DeviceSound.voice(tape, sent)
        engine.attach(voice)
        engine.connect(voice, to: engine.mainMixerNode, format: sent)
        try engine.start()
        tape.add([Float](repeating: 0.5, count: 9_600), at: 0)
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: played, frameCapacity: 960))
        var loudest: Float = 0
        for _ in 0..<20 {
            #expect(try engine.renderOffline(960, to: buffer) == .success)
            let samples = try #require(buffer.floatChannelData?[0])
            loudest = max(loudest, UnsafeBufferPointer(start: samples, count: 960).max() ?? 0)
        }
        #expect(loudest > 0.3)
        #expect(tape.now >= 0.4)
        engine.stop()
    }
}

extension Double {
    fileprivate func isNearly(_ other: Double) -> Bool { abs(self - other) < 0.0001 }
}
