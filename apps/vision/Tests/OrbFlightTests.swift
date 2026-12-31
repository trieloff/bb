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
    private func fly(_ talk: PageTalk, from start: Double, for seconds: Double = 3) -> [OrbFlight.Moment] {
        var moments: [OrbFlight.Moment] = []
        for time in stride(from: start, to: start + seconds, by: 1 / 60) {
            guard let trip = talk.flight.trip else { break }
            let arrival = OrbArrival(kind: trip.kind, isHere: trip.isHere, from: OrbFlight.sign)
            let way =
                trip.isOfBar
                ? talk.flight.wayFromBar(trip, at: time) : talk.orb.way(arrival, OrbState(talk.call), at: time)
            let moment = talk.flight.moment(trip, way: way, at: time, in: window)
            moments.append(moment)
            talk.flight.show(full: moment.showsFull)
            if moment.isDone { talk.flight.settle() }
        }
        return moments
    }

    private func isNear(_ frame: CGRect?, _ place: CGRect) -> Bool {
        frame.map { hypot($0.midX - place.midX, $0.midY - place.midY) < 0.5 } ?? false
    }

    private func expectSmooth(_ moments: [OrbFlight.Moment]) {
        for (one, next) in zip(moments, moments.dropFirst()) {
            #expect(
                hypot(one.frame.midX - next.frame.midX, one.frame.midY - next.frame.midY) < 90,
                "The orb jumps from \(one.frame) to \(next.frame)")
            guard let before = one.ground, let after = next.ground else { continue }
            #expect(abs(before.width - after.width) < 60, "The ground jumps from \(before) to \(after)")
        }
    }

    private func pressed() throws -> PageTalk {
        let talk = PageTalk()
        talk.flight.find = { [button] in button }
        talk.flight.press()
        talk.receive(try call("connecting"))
        return talk
    }

    private var full: CGRect { CGRect(origin: .zero, size: window) }
    private let large = CGRect(x: 100, y: 120, width: 200, height: 200)

    @Test(.disabled(if: Self.isVision)) func growsOutOfTheButtonIntoTheFullViewAndBack() throws {
        let talk = try pressed()
        #expect(talk.isFull && !talk.showsFull && talk.flight.trip == .init(kind: .opens, hasGround: true))
        var there = fly(talk, from: 0, for: 0.3)
        #expect(!talk.showsFull, "The full view is there before the ground covers its place")
        there += fly(talk, from: 0.3, for: 0.2)
        #expect(talk.showsFull && talk.flight.trip != nil)
        // Only now it's laid out, a little elsewhere than thought.
        talk.flight.sit(id, at: .init(frame: large))
        there += fly(talk, from: 0.5)
        #expect(talk.flight.trip == nil && talk.showsFull, "It never gets there")
        #expect(isNear(there.first?.frame, button) && isNear(there.last?.frame, large))
        #expect(isNear(there.first?.ground, button) && there.last?.ground == full)
        #expect(there.allSatisfy { $0.ground?.insetBy(dx: -1, dy: -1).contains($0.frame) == true })

        talk.receive(try call("speaking"))
        talk.receive(try call("idle"))
        #expect(talk.showsFull && talk.staged?.state == .speaking, "It says something else on its way out")
        let back = fly(talk, from: 60)
        talk.flight.rise(id)
        #expect(!talk.showsFull && talk.flight.trip == nil)
        #expect(back.allSatisfy { $0.veil == 1 || $0.ground == full || $0.opacity < 1 }, "The app shows through")
        #expect(isNear(back.first?.frame, large) && isNear(back.last?.frame, button))
        #expect(isNear(back.last?.ground, button))
        expectSmooth(there + back)
    }

    @Test(.disabled(if: Self.isVision)) func growsIntoThePanelBesideTheApp() throws {
        let talk = PageTalk()
        let panel = CGRect(x: 60, y: 110, width: 320, height: 500)
        talk.flight.isBeside = true
        talk.flight.find = { [button] in button }
        talk.flight.press()
        talk.receive(try call("connecting"))
        // It's laid out a frame later.
        var there = fly(talk, from: 0, for: 0.02)
        talk.flight.panel = panel
        talk.flight.sit(id, at: .init(frame: CGRect(x: 130, y: 180, width: 180, height: 180)))
        there += fly(talk, from: 0.02)
        #expect(isNear(there.last?.ground, panel) && talk.flight.trip == nil)
        #expect(abs((there.last?.ground?.height ?? 0) - panel.height) < 1)
        expectSmooth(there)
    }

    private let lower = CGRect(x: 0, y: 400, width: 400, height: 400)
    private let orbBelow = CGRect(x: 100, y: 420, width: 200, height: 200)

    private func pressedAboveTheFold() throws -> PageTalk {
        let talk = PageTalk()
        (talk.flight.isBeside, talk.flight.isBelow, talk.flight.panel) = (true, true, lower)
        talk.flight.find = { [button] in button }
        talk.flight.press()
        talk.receive(try call("connecting"))
        return talk
    }

    @Test(.disabled(if: Self.isVision)) func growsOnlyBelowTheFold() throws {
        let talk = try pressedAboveTheFold()
        var there = fly(talk, from: 0, for: 0.1)
        talk.flight.sit(id, at: .init(frame: orbBelow))
        there += fly(talk, from: 0.1)
        #expect(talk.flight.trip == nil && talk.showsFull)
        #expect(isNear(there.first?.frame, button) && isNear(there.last?.frame, orbBelow))
        #expect(isNear(there.last?.ground, lower) && abs((there.last?.ground?.height ?? 0) - lower.height) < 1)
        talk.receive(try call("idle"))
        let back = fly(talk, from: 60)
        #expect(isNear(back.last?.frame, button))
        for moment in there + back {
            #expect(moment.ground.map { lower.insetBy(dx: -1, dy: -1).contains($0) } == true, "It covers the app")
        }
        expectSmooth(there + back)
    }

    @Test(.disabled(if: Self.isVision)) func fliesBetweenTheBarAndTheLowerHalf() throws {
        let talk = try pressedAboveTheFold()
        talk.flight.sit(id, at: .init(frame: orbBelow))
        fly(talk, from: 0)

        talk.show(full: false)
        #expect(!talk.isFull && talk.showsFull, "The lower half is bare before the ground covers it")
        var small = fly(talk, from: 20, for: 0.05)
        let inBar = UUID()
        talk.flight.sit(inBar, at: .init(frame: bar))
        small += fly(talk, from: 20.05)
        talk.flight.rise(id)
        #expect(talk.flight.trip == nil && !talk.showsFull && isNear(small.last?.frame, bar))

        talk.show(full: true)
        #expect(talk.isFull && !talk.showsFull)
        var large = fly(talk, from: 40, for: 0.05)
        talk.flight.sit(id, at: .init(frame: orbBelow))
        large += fly(talk, from: 40.05)
        talk.flight.rise(inBar)
        #expect(talk.flight.trip == nil && talk.showsFull)
        #expect(isNear(large.first?.frame, bar) && isNear(large.last?.frame, orbBelow))
        #expect((small + large).allSatisfy { $0.opacity == 1 })
        expectSmooth(small)
        expectSmooth(large)
        // The next way home begins at the orb, not at the icon.
        talk.receive(try call("idle"))
        #expect(isNear(fly(talk, from: 60).first?.frame, orbBelow))
    }

    @Test(.disabled(if: Self.isVision)) func goesBackFromTheBarWithoutTheGround() throws {
        let talk = try pressed()
        talk.flight.sit(id, at: .init(frame: large))
        fly(talk, from: 0)
        talk.isFull = false
        talk.flight.rise(id)
        talk.flight.sit(id, at: .init(frame: bar))
        talk.receive(try call("idle"))
        #expect(talk.flight.trip == .init(kind: .opens, isHere: false))
        let back = fly(talk, from: 60)
        #expect(back.allSatisfy { $0.ground == nil })
        #expect(isNear(back.first?.frame, bar) && isNear(back.last?.frame, button))
        expectSmooth(back)
    }

    @Test(.disabled(if: Self.isVision), arguments: [0.15, 0.3, 0.5]) func turnsRoundOnTheWay(after time: Double) throws {
        let talk = try pressed()
        var moments = fly(talk, from: 0, for: time)
        talk.receive(try call("idle"))
        moments += fly(talk, from: time, for: 0.07)
        #expect(talk.flight.trip?.isHere == false)
        talk.flight.press()
        talk.receive(try call("connecting"))
        #expect(talk.isFull && talk.flight.trip?.isHere == true)
        moments += fly(talk, from: time + 0.07, for: 0.4)
        talk.flight.sit(id, at: .init(frame: large))
        moments += fly(talk, from: time + 0.47)
        #expect(talk.flight.trip == nil && talk.showsFull && isNear(moments.last?.frame, large))
        expectSmooth(moments)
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
        #expect(talk.flight.trip == .init(kind: .meets, hasGround: true, showsFull: true))
        talk.flight.sit(id, at: .init(frame: large))
        let there = fly(talk, from: 0)
        #expect(there.first?.frame.midY == window.height / 2 && there.first?.ground == full && talk.flight.trip == nil)
        talk.receive(try call("speaking"))
        talk.receive(try call("idle"))
        // The bar has it again a moment later.
        var back = fly(talk, from: 9, for: 0.1)
        talk.flight.find = { [button] in button }
        back += fly(talk, from: 9.1)
        #expect(isNear(back.last?.frame, button))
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
        flight.begin(isPressed: flight.takePress())
        #expect(flight.trip == nil && flight.inPlace?.isHere == true)
        flight.sit(id, at: .init(frame: bar))
        flight.end(isGone: true, isFull: true)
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
