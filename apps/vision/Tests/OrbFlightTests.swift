import SwiftUI
import Testing

@testable import BBVision

/// The orb's way from the button and back, which nobody can stop to look at.
@MainActor
struct OrbFlightTests {
    private let window = CGSize(width: 400, height: 800)
    private let button = CGRect(x: 340, y: 60, width: 44, height: 44)
    private let bar = CGRect(x: 20, y: 700, width: 28, height: 28)
    private let id = UUID()

    private func call(_ state: String) throws -> TalkReport {
        let json = """
            {"state":"\(state)","muted":false,"needsSettings":false,"answers":[],
             "lines":{"dropped":0,"kept":0,"added":[]}}
            """
        return try JSONDecoder().decode(TalkReport.self, from: Data(json.utf8))
    }

    /// Draws on as the layer does, until it's there or for so long.
    @discardableResult
    private func fly(_ talk: PageTalk, from start: Double, for seconds: Double = 3) -> [CGRect] {
        var frames: [CGRect] = []
        for time in stride(from: start, to: start + seconds, by: 1 / 60) {
            guard let trip = talk.flight.trip else { break }
            let arrival = OrbArrival(kind: trip.kind, isHere: trip.isHere, from: OrbFlight.sign)
            let way = talk.orb.way(arrival, OrbState(talk.call), at: time)
            let moment = talk.flight.moment(trip, way: way, at: time, in: window)
            frames.append(moment.frame)
            if moment.isDone { talk.flight.settle() }
        }
        return frames
    }

    private func isNear(_ frame: CGRect?, _ place: CGRect) -> Bool {
        frame.map { hypot($0.midX - place.midX, $0.midY - place.midY) < 0.5 } ?? false
    }

    private func expectSmooth(_ frames: [CGRect]) {
        for (one, next) in zip(frames, frames.dropFirst()) {
            #expect(hypot(one.midX - next.midX, one.midY - next.midY) < 90, "It jumps from \(one) to \(next)")
        }
    }

    @Test(.disabled(if: Self.isVision)) func goesFromTheButtonToTheBarAndBack() throws {
        let talk = PageTalk()
        talk.flight.find = { [button] in button }
        talk.flight.press()
        talk.receive(try call("connecting"))
        #expect(talk.flight.trip == .init(kind: .opens))
        talk.flight.sit(id, at: .init(frame: bar))
        let there = fly(talk, from: 0)
        #expect(talk.flight.trip == nil, "It never gets there")
        #expect(there.first?.midX == button.midX && isNear(there.last, bar))
        talk.receive(try call("listening"))
        talk.receive(try call("idle"))
        talk.flight.rise(id)
        #expect(talk.flight.trip?.isHere == false)
        let back = fly(talk, from: 60)
        #expect(talk.flight.trip == nil && isNear(back.first, bar) && isNear(back.last, button))
        expectSmooth(there + back)
    }

    @Test(.disabled(if: Self.isVision)) func turnsRoundOnTheWay() throws {
        let talk = PageTalk()
        talk.flight.find = { [button] in button }
        talk.flight.press()
        talk.receive(try call("connecting"))
        talk.flight.sit(id, at: .init(frame: bar))
        var frames = fly(talk, from: 0, for: 0.3)
        talk.receive(try call("idle"))
        talk.flight.rise(id)
        frames += fly(talk, from: 0.3, for: 0.2)
        #expect(talk.flight.trip?.isHere == false)
        talk.flight.press()
        talk.receive(try call("connecting"))
        // The bar comes again a little elsewhere.
        talk.flight.sit(UUID(), at: .init(frame: bar.offsetBy(dx: 0, dy: -60)))
        frames += fly(talk, from: 0.5)
        #expect(talk.flight.trip == nil && isNear(frames.last, bar.offsetBy(dx: 0, dy: -60)))
        expectSmooth(frames)
    }

    @Test(.disabled(if: Self.isVision)) func goesBackIfTheTalkFailsOnTheWay() throws {
        let talk = PageTalk()
        talk.flight.press()
        talk.receive(try call("connecting"))
        fly(talk, from: 0, for: 0.2)
        talk.receive(try call("failed"))
        #expect(talk.flight.trip?.isHere == false)
        fly(talk, from: 0.2)
        #expect(talk.flight.trip == nil && talk.shown?.state == .failed)
    }

    @Test(.disabled(if: Self.isVision)) func findsTheButtonAfterATalkThatWasntBegunWithIt() throws {
        let talk = PageTalk()
        talk.expect()
        #expect(talk.flight.trip == .init(kind: .meets, hasGround: true))
        talk.flight.sit(id, at: .init(frame: CGRect(x: 100, y: 120, width: 200, height: 200)))
        let there = fly(talk, from: 0)
        #expect(there.first?.midY == window.height / 2 && talk.flight.trip == nil)
        talk.receive(try call("speaking"))
        talk.receive(try call("idle"))
        // The bar has it again a moment later.
        var back = fly(talk, from: 9, for: 0.1)
        talk.flight.find = { [button] in button }
        back += fly(talk, from: 9.1)
        #expect(isNear(back.last, button))
        expectSmooth(there + back)
    }

    @Test func staysAwayFromATalkNobodyPressedFor() throws {
        let talk = PageTalk()
        talk.receive(try call("connecting"))
        #expect(talk.flight.trip == nil && talk.flight.inPlace == nil)
        // With a word left to say, the bar stays, and the orb with it.
        talk.flight.sit(id, at: .init(frame: bar))
        talk.receive(try call("ended"))
        #expect(talk.flight.trip == nil)
    }

    @Test func growsNowhereWithoutMotion() {
        let flight = OrbFlight(OrbMemory(), isCalm: { true })
        flight.press()
        flight.begin()
        #expect(flight.trip == nil && flight.inPlace?.isHere == true)
        flight.sit(id, at: .init(frame: bar))
        flight.end(isGone: true)
        #expect(flight.trip == nil && flight.inPlace == nil)
    }

    @Test func showsTheTalkTheAppWasOpenedForUntilThePageHasIt() throws {
        let talk = PageTalk()
        talk.expect()
        #expect(talk.isFull && talk.call?.state == .connecting)
        // The page loads, and says that there's none.
        talk.clear()
        talk.receive(nil)
        talk.receive(try call("idle"))
        #expect(talk.isFull && talk.call?.state == .connecting)
        talk.receive(try call("listening"))
        #expect(talk.isFull && talk.call?.state == .listening)
        talk.receive(try call("idle"))
        #expect(talk.shown == nil && !talk.isFull)
    }

    @Test func leavesATalkAloneThatIsThere() throws {
        let talk = PageTalk()
        talk.receive(try call("speaking"))
        talk.expect()
        #expect(talk.call?.state == .speaking && talk.flight.trip == nil)
    }

    @Test func neverStartsATalkGivenUpBeforeThePageWasThere() async {
        let talk = PageTalk()
        var told: [String] = []
        talk.page = { function, _ in told.append(function) }
        talk.ask = { _ in
            talk.hangUp()
            return true
        }
        talk.expect()
        #expect(await talk.begin() == false)
        #expect(!told.contains("start") && talk.shown == nil && !talk.isFull)
    }

    private nonisolated static let isVision: Bool = {
        #if os(visionOS)
            true
        #else
            false
        #endif
    }()
}
