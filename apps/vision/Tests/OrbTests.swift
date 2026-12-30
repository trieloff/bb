import Foundation
import Testing
import UIKit

@testable import BBVision

@MainActor
struct OrbTests {
    @Test(arguments: ["OrbTokens.h", "OrbState.swift"])
    func isWrittenFromItsOneSource(_ name: String) throws {
        let folder = AppFiles.folder.appending(path: "Orb")
        let spec = try OrbSpec(folder.appending(path: "orb.json"))
        let written = try String(contentsOf: folder.appending(path: name), encoding: .utf8)
        #expect(
            written == (name == "OrbTokens.h" ? spec.header : spec.swift),
            "Write it anew with Orb/tools/orb.swift, which says how")
    }

    private func call(_ state: TalkCall.State, muted: Bool = false, saying text: String? = nil) -> TalkCall {
        TalkCall(
            state: state, muted: muted, needsSettings: false, answers: [],
            lines: text.map { [.init(id: "1", role: .agent, text: $0, ok: nil)] } ?? [])
    }

    @Test func showsWhatCountsMost() {
        #expect(OrbState(nil) == .over && OrbState(call(.ended, muted: true)) == .over)
        #expect(OrbState(call(.reconnecting, muted: true)) == .connecting)
        #expect(OrbState(call(.speaking, muted: true)) == .speaking)
        #expect(OrbState(call(.thinking, muted: true)) == .working)
        #expect(OrbState(call(.listening, muted: true)) == .muted)
        #expect(OrbState(call(.listening)) == .listening)
    }

    @Test func saysItsStateOnce() {
        let words = "Three wait"
        #expect(call(.speaking, saying: words).spoken(at: .now) == "Speaking, Three wait")
        #expect(call(.thinking, muted: true, saying: words).spoken(at: .now) == "Working, Three wait")
        #expect(call(.listening, muted: true, saying: words).spoken(at: .now) == "Muted")
        #expect(call(.connecting).spoken(at: .now) == "Connecting…")
    }

    @Test func meltsFromOneStateIntoTheNext() {
        let memory = OrbMemory()
        #expect(memory.step(to: .speaking, level: 0, at: 0).blend == 0, "It came from another state")
        #expect(memory.step(to: .muted, level: 0, at: 1).from == .speaking)
        let half = memory.step(to: .muted, level: 0, at: 1.225)
        #expect(half.from == .speaking && abs(half.blend - 0.5) < 0.01)
        let whole = memory.step(to: .muted, level: 0, at: 1.5)
        #expect(whole.from == .muted && whole.blend == 0)
    }

    @Test func givesTheOrbOnlyWhatTheRestLeaves() {
        let screen = TalkRoom(height: 600, word: 25)
        let alone = screen.place(width: 350, room: 600, rest: 60)
        #expect(alone.top + alone.height / 2 == 150, "It isn't in the middle of the upper half")
        for rest in stride(from: 0.0, through: 900, by: 10) {
            let place = screen.place(width: 350, room: 600, rest: rest)
            #expect(place.end + rest <= max(600, rest), "It takes room from the rest at \(rest)")
            #expect(place.height <= alone.height && place.height >= 0)
        }
        #expect(screen.place(width: 350, room: 600, rest: 500).height > 0)
        #expect(screen.place(width: 350, room: 600, rest: 520) == TalkRoom.Place())
        // A panel is no higher than it has to be.
        let panel = TalkRoom(word: 25, most: 180).place(width: 400, room: 900, rest: 200)
        #expect(panel.top == 0 && panel.height == 180 + 25 + TalkRoom.gap)
    }

    @Test func takesTheThreadsHueForBothColours() {
        // OKLCH 0.70 0.13 25 and 0.76 0.12 63, as the browser's control has them.
        let warm = OrbSubject.colours(hue: 25)
        #expect(warm.above.x > warm.above.y && warm.above.y > warm.above.z)
        for hue in stride(from: 0, to: 360, by: 15) {
            let (above, below) = OrbSubject.colours(hue: hue)
            for (colour, lightness, chroma, angle) in [(above, 0.70, 0.13, hue), (below, 0.76, 0.12, hue + 38)] {
                let wanted = Oklab.linear(lightness, chroma, Double(angle)).map(encoded)
                for part in 0..<3 where wanted.allSatisfy({ (0...1).contains($0) }) {
                    #expect(abs(Double(colour[part]) - wanted[part]) < 0.01, "\(hue)")
                }
            }
        }
    }

    private func encoded(_ linear: Double) -> Double {
        linear <= 0.0031308 ? linear * 12.92 : 1.055 * pow(linear, 1 / 2.4) - 0.055
    }

    /// One colour all over.
    private func plain(_ colour: SIMD3<Double>) throws -> CGImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.preferredRange = .standard
        let size = CGSize(width: OrbSubject.side, height: OrbSubject.side)
        return try #require(
            UIGraphicsImageRenderer(size: size, format: format).image {
                UIColor(red: colour.x, green: colour.y, blue: colour.z, alpha: 1).setFill()
                $0.fill(CGRect(origin: .zero, size: size))
            }.cgImage)
    }

    private func bytes(_ picture: CGImage?) throws -> [UInt8] {
        Array(try #require(picture?.dataProvider?.data) as Data)
    }

    @Test func leavesTheOtherHalfEmptyIfOnlyOneHasAPicture() throws {
        let red = OrbSubject(above: .one, below: .one, picture: try plain([1, 0, 0]))
        let bare = OrbSubject(above: .one, below: .one)
        #expect(OrbSubject.pair(nil, nil) == nil && OrbSubject.pair(bare, nil) == nil)
        for (before, now, place) in [(red, bare, 0), (bare, red, 1)] {
            let pair = try #require(OrbSubject.pair(before, now))
            #expect(pair.width == 2 * OrbSubject.side && pair.height == OrbSubject.side)
            let pixels = try bytes(pair)
            let halves = [OrbSubject.side / 2, OrbSubject.side * 3 / 2].map { pixels[$0 * 4] }
            #expect(halves[place] == 255 && halves[1 - place] == 0)
        }
    }

    @Test func drawsAsEverWithoutASubject() throws {
        let folder = AppFiles.folder.appending(path: "Orb")
        let renderer = try OrbRenderer(
            spec: OrbSpec(folder.appending(path: "orb.json")),
            shader: String(contentsOf: folder.appending(path: "orb.shader"), encoding: .utf8))
        var plain = OrbLook()
        plain.time = 0.7
        let before = try bytes(renderer.picture(plain, side: 60))
        // With whatever hangs there from another one.
        let subject = OrbSubject(above: [1, 0, 0], below: [1, 0, 0], picture: try self.plain([1, 0, 0]))
        renderer.hang(OrbSubject.pair(subject, subject))
        #expect(try bytes(renderer.picture(plain, side: 60)) == before)
        plain.mirror(subject)
        #expect(try bytes(renderer.picture(plain, side: 60)) != before)
        // What it was about before is gone once the icon's light has poured in.
        plain.mirror(nil, after: subject)
        #expect(try bytes(renderer.picture(plain, side: 60)) == before)
    }

    @Test func comesOutOfTheIconAndTurnsRoundAnywhere() {
        let memory = OrbMemory()
        var arrival = OrbArrival(kind: .meets, isHere: true, from: 120)
        #expect(memory.way(nil, .listening, at: 0) == 1)
        #expect(memory.way(arrival, .connecting, at: 1) == 0)
        #expect(abs(memory.way(arrival, .connecting, at: 1 + OrbWay.meets.there / 2) - 0.5) < 0.01)
        arrival.isHere = false
        let turned = 1 + OrbWay.meets.there / 2
        #expect(abs(memory.way(arrival, .over, at: turned + OrbWay.meets.back / 4) - 0.25) < 0.01)
        #expect(memory.way(arrival, .over, at: turned + OrbWay.meets.back) == 0)
    }

    @Test func givesWayOnceTheTalkIsThere() {
        let arrival = OrbArrival(kind: .meets, isHere: true, from: 120)
        #expect(OrbMemory().way(arrival, .listening, at: 5) == 1, "It hides a talk that's there")
        let memory = OrbMemory()
        #expect(memory.way(arrival, .connecting, at: 5) == 0)
        #expect(memory.way(arrival, .listening, at: 5 + OrbWay.givesWay) == 1)
        // The eye opens from a tap, and always from the start.
        #expect(OrbMemory().way(.init(kind: .opens, isHere: true, from: 28), .listening, at: 5) == 0)
    }

    @Test func staysWhatItWasOnItsWayBack() {
        let memory = OrbMemory()
        var arrival = OrbArrival(kind: .opens, isHere: true, from: 28)
        #expect(memory.shown(.speaking, arrival) == .speaking)
        arrival.isHere = false
        #expect(memory.shown(.over, arrival) == .speaking)
        #expect(memory.shown(.over, nil) == .over)
        arrival.isHere = true
        #expect(OrbMemory().shown(.over, arrival) == .connecting, "It's over before it began")
    }

    @Test func isTheDropAtTheEndOfEitherWay() throws {
        let folder = AppFiles.folder.appending(path: "Orb")
        let renderer = try OrbRenderer(
            spec: OrbSpec(folder.appending(path: "orb.json")),
            shader: String(contentsOf: folder.appending(path: "orb.shader"), encoding: .utf8))
        for state in OrbState.allCases {
            var look = OrbLook()
            (look.from, look.to, look.time) = (Float(state.rawValue), Float(state.rawValue), 0.7)
            let drop = try bytes(renderer.picture(look, side: 60))
            for opens in [Float(0), 1] {
                (look.opens, look.way) = (opens, 1)
                #expect(try bytes(renderer.picture(look, side: 60)) == drop, "\(state)")
                look.way = 0.999
                let almost = try bytes(renderer.picture(look, side: 60))
                let most = zip(almost, drop).map { abs(Int($0) - Int($1)) }.max() ?? 0
                #expect(most < 24, "\(state) jumps by \(most) at the end")
            }
        }
    }

    @Test func poursEachSubjectInAfterTheOther() {
        let subjects = [1, 2, 3].map { OrbSubject(above: .init(repeating: $0), below: .zero) }
        let memory = OrbMemory()
        #expect(memory.mirror(subjects[0], at: 5).melt == 1, "The first one isn't there at once")
        #expect(memory.mirror(subjects[1], at: 6).melt == 0)
        let half = memory.mirror(subjects[2], at: 6.55)
        #expect(half.before == subjects[0] && half.now == subjects[1] && abs(half.melt - 0.5) < 0.01)
        #expect(memory.mirror(subjects[2], at: 7.2).melt == 1)
        let next = memory.mirror(subjects[2], at: 7.3)
        #expect(next.before == subjects[1] && next.now == subjects[2] && next.melt == 0)
        let calm = memory.mirror(nil, at: 7.4, isCalm: true)
        #expect(calm.now == nil && calm.before == nil && calm.melt == 1)
    }
}
