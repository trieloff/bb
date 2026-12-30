import Foundation
import Testing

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
}
