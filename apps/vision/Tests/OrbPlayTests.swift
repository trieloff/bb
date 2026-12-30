import SwiftUI
import Testing
import simd

@testable import BBVision

/// What a voice and a finger do to the orb, in numbers.
@MainActor
struct OrbPlayTests {
    /// Heard in messages of 32 numbers, 15 times a second, as the page sends them.
    private func heights(of sound: (Double) -> Double, for seconds: Double = 1.4, level: Double = 0.6) -> [Float] {
        var voice = OrbVoice()
        let pace = 1 / 15.0
        var time = 0.0
        while time < seconds {
            let wave = (0..<32).map { slot in
                let start = time + pace * Double(slot) / 32
                return (0..<40).map { sound(start + pace / 32 * Double($0) / 40) }.max { abs($0) < abs($1) } ?? 0
            }
            time += pace
            voice.hear(wave, level: wave.contains { abs($0) > 0.02 } ? level : 0, at: time)
        }
        return voice.heights(at: time)
    }

    /// How often it crosses the middle.
    private func rings(_ heights: [Float]) -> Int { zip(heights, heights.dropFirst()).count { $0 * $1 < 0 } }
    private func most(_ heights: [Float]) -> Float { heights.map(abs).max() ?? 0 }

    private func vowel(_ time: Double) -> Double {
        0.7 * exp(-(time * 120).truncatingRemainder(dividingBy: 1) * 5) * sin(2 * .pi * 720 * time)
    }

    @Test func isCalmInSilence() { #expect(most(heights { _ in 0 }) == 0) }

    @Test func tellsAWhistleFromAVowel() {
        let vowel = heights(of: vowel)
        let whistle = heights { 0.5 * sin(2 * .pi * 1500 * $0) }
        #expect(rings(whistle) >= rings(vowel) * 2 && rings(vowel) >= 3)
        #expect(most(vowel) > most(whistle) * 1.5 && most(whistle) > 0.003)
    }

    @Test func makesOneRingOfAPAndCarriesItToTheMiddle() {
        var voice = OrbVoice()
        let burst = (0..<32).map { $0 < 14 ? 0.9 * (Double($0 % 3) - 1) : 0 }
        for beat in 1...4 { voice.hear(.init(repeating: 0, count: 32), level: 0, at: Double(beat) / 15) }
        voice.hear(burst, level: 0.7, at: 5 / 15)
        func place(at time: Double) -> Int? {
            let heights = voice.heights(at: time).map(abs)
            return heights.indices.max { heights[$0] < heights[$1] }
        }
        let start = 5 / 15 + OrbTimes.voiceDelay
        for beat in 6...20 { voice.hear(.init(repeating: 0, count: 32), level: 0, at: Double(beat) / 15) }
        let early = voice.heights(at: start), late = voice.heights(at: start + 0.4)
        #expect(most(early) > 0.01 && early.count { abs($0) > most(early) / 3 } < 12, "It's more than one ring")
        let travelled = Double((place(at: start + 0.4) ?? 0) - (place(at: start) ?? 0)) / OrbVoice.rate
        #expect(abs(travelled - 0.4) < 0.03)
        #expect(most(late) > 0.01 && most(voice.heights(at: start + OrbTimes.voiceTravel + 0.3)) == 0)
    }

    /// Between two messages and with one that's late nothing jumps.
    @Test func movesEvenly() {
        var voice = OrbVoice()
        var last: [Float]?
        var next = 1 / 15.0, from = 0.0
        for frame in 1...90 {
            let time = Double(frame) / 60
            if time >= next {
                voice.hear((0..<32).map { vowel(from + (time - from) * Double($0) / 32) }, level: 0.6, at: time)
                (from, next) = (time, time + (frame % 5 == 0 ? 0.09 : 0.066))
            }
            let heights = voice.heights(at: time)
            if let last, time > 0.4 {
                let step = zip(heights, last).map { abs($0 - $1) }.max() ?? 0
                #expect(step < 0.025, "It jumps by \(step)")
            }
            last = heights
        }
    }

    @Test func makesDoWithTheLevel() {
        var voice = OrbVoice()
        for frame in 0...90 { voice.fill(level: frame > 30 ? 0.6 : 0, until: Double(frame) / 60) }
        #expect(most(voice.heights(at: 1.5)) > 0.01)
        for frame in 91...190 { voice.fill(level: 0, until: Double(frame) / 60) }
        #expect(most(voice.heights(at: 190 / 60)) == 0)
    }

    private func dents(_ life: OrbLife) -> [[Float]] {
        (0..<OrbTimes.touches).map { index in
            let start = OrbTimes.voiceSteps + index * 6
            return Array(life.values[start..<start + 6])
        }
    }

    @Test func givesWaySpringsBackAndComesToRest() async {
        let play = OrbPlay()
        #expect(!play.isMoving)
        play.touch(at: [0.1, 0.2], strength: 1, time: 0)
        #expect(play.isMoving)
        var depths: [Float] = []
        for frame in 0...20 { depths.append(dents(play.life(level: 0, at: Double(frame) / 60))[0][3]) }
        #expect(depths[4] > 0.05, "It answers late")
        for frame in 21...60 { _ = play.life(level: 0, at: Double(frame) / 60) }
        #expect(dents(play.life(level: 0, at: 61 / 60))[0][3] > 0.08, "It doesn't keep the dent")
        play.release(at: 61 / 60)
        depths = (62...400).map { dents(play.life(level: 0, at: Double($0) / 60))[0][3] }
        #expect((depths.min() ?? 0) < -0.01, "It doesn't swing")
        #expect(play.life(level: 0, at: 401 / 60) == .none)
        await Task.yield()
        #expect(!play.isMoving, "It costs frames at rest")
    }

    @Test func holdsTogetherHoweverOftenItsTapped() {
        let play = OrbPlay()
        for tap in 0..<40 {
            let time = Double(tap) / 12
            play.touch(at: [Double(tap % 3) * 0.05, 0.1], strength: 1, time: time)
            play.release(at: time + 0.02)
            for part in 0..<5 {
                for dent in dents(play.life(level: 0, at: time + Double(part) / 60)) {
                    #expect(abs(dent[3]) <= Float(1.5 * OrbTimes.depth) && dent.allSatisfy(\.isFinite))
                }
            }
        }
    }

    @Test func keepsWhatsUnderTheFingerThereAndFindsBack() {
        var turn = OrbTurn()
        turn.hold(at: [0, 0], time: 0)
        for step in 1...6 { turn.drag(to: [0.05 * Double(step), 0], time: Double(step) / 60) }
        let front = turn.turned.act([0, 0, 1])
        #expect(abs(front.x * OrbPlay.ball - 0.3) < 0.01 && abs(front.y) < 0.001, "It slips under the finger")
        turn.release(at: 0.1)
        #expect(simd_length(turn.speed) > 3)
        let angle = turn.turned.angle
        for _ in 0..<60 { turn.move(1 / 240, at: 0.35) }
        #expect(turn.turned.angle > angle + 0.5, "It doesn't run on")
        var seconds = 0.25
        while !turn.isHome, seconds < 12 {
            turn.move(1 / 240, at: seconds)
            seconds += 1 / 240
        }
        #expect(seconds < 7, "It takes \(seconds) s to find back")
    }

    @Test func doesntFlickFromAFingerThatWaited() {
        var turn = OrbTurn()
        turn.hold(at: [0, 0], time: 0)
        turn.drag(to: [0.2, 0.1], time: 0.05)
        turn.release(at: 0.4)
        #expect(turn.speed == .zero)
    }

    @Test func takesOnlyTouchesOnTheOrb() {
        let side = 200.0
        let reach = OrbReach().path(in: CGRect(x: 0, y: 0, width: side, height: side))
        for point in [CGPoint(x: 100, y: 100), CGPoint(x: 100, y: 30), CGPoint(x: 165, y: 100)] {
            #expect(reach.contains(point))
        }
        for point in [CGPoint(x: 8, y: 100), CGPoint(x: 30, y: 30), CGPoint(x: 100, y: 196)] {
            #expect(!reach.contains(point), "The orb takes what the view needs to scroll")
        }
        #expect(OrbReach.place(CGPoint(x: 150, y: 50), side: side) == [0.5, 0.5])
    }

    @Test(arguments: OrbSound.allCases) func soundsShortAndQuiet(_ sound: OrbSound) {
        let light = sound.samples(strength: 0, chance: (0.5, 0.5)), hard = sound.samples(strength: 1, chance: (0.5, 0.5))
        #expect(Double(light.count) / OrbSound.rate < 0.2)
        #expect((hard.map(abs).max() ?? 1) <= OrbSound.peak + 0.0001 && hard.last == 0)
        func turns(_ samples: [Double]) -> Int { zip(samples, samples.dropFirst()).count { $0 * $1 < 0 } }
        #expect(turns(light) > turns(hard), "A light touch isn't higher")
        #expect(sound.samples(strength: 0, chance: (0.1, 0.5)) != light)
    }
}
