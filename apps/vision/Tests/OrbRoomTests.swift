import Foundation
import Metal
import Testing
import simd

@testable import BBVision

/// Where a talk's orb is on Apple Vision Pro, how it gets there, and when it's drawn.
struct OrbRoomTests {
    @Test func opensWhereItWasLast() {
        var housing = OrbHousing()
        housing.begin()
        #expect(housing.now == .room, "The first talk isn't in the room")
        housing.move(to: .volume)
        housing.end()
        #expect(housing.now == nil)
        housing.begin()
        #expect(housing.now == .volume)
        housing.move(to: .room)
        housing.end()
        // Without a talk there's nothing to move.
        housing.move(to: .volume)
        housing.begin()
        #expect(housing.now == .room)
    }

    @Test func goesOnInAVolumeWithoutTheRoom() {
        var refused = OrbHousing()
        refused.begin()
        refused.isRefused()
        #expect(refused.now == .volume && refused.last == .room, "It doesn't ask for the room again next time")
        var lost = OrbHousing()
        lost.begin()
        lost.losesRoom()
        #expect(lost.now == .volume && lost.last == .volume)
        // The room also closes when the talk is over, or has moved on.
        lost.end()
        lost.losesRoom()
        #expect(lost.now == nil)
    }

    /// Someone at a place in the room, looking to the side and up by so many degrees.
    private func head(at place: SIMD3<Float> = [1, 1.5, 2], turned: Float = 0, up: Float = 0) -> simd_float4x4 {
        let turn =
            simd_quatf(angle: turned * .pi / 180, axis: [0, 1, 0]) * simd_quatf(angle: up * .pi / 180, axis: [1, 0, 0])
        var head = simd_float4x4(turn)
        head[3] = SIMD4(place, 1)
        return head
    }

    @Test func hangsBeforeThePersonAndABitBelowTheirEyes() {
        for turned in stride(from: Float(-180), to: 180, by: 45) {
            for up: Float in [-90, -60, -20, 0, 20, 89] {
                let head = head(turned: turned, up: up)
                let way = OrbPlace.ahead(of: head) - head.place
                let ahead = SIMD2(-sin(turned * .pi / 180), -cos(turned * .pi / 180))
                #expect(dot(normalize(SIMD2(way.x, way.z)), ahead) > 0.99, "\(turned)°, \(up)° up")
                #expect((0.85...1.3).contains(length(way)), "\(length(way)) m at \(up)° up")
                #expect((-0.68...0.32).contains(way.y))
            }
        }
        #expect(OrbPlace.ahead(of: head()).y < 1.5)
    }

    /// So that the thread stays readable.
    @Test func beginsBesideTheWindow() {
        let head = head(at: [0, 1.6, 0])
        for (distance, half) in [(Float(2), Float(1.07)), (1.5, 0.6), (1.2, 0.9)] {
            let window = OrbPlace.Window(right: [half, 1.5, -distance], bottom: [0, 1, -distance])
            let place = OrbPlace.begin(before: head, window: window)
            #expect(place.x > 0 && place.y < 1.6 && place.y > 1.2)
            #expect(abs(length(SIMD2(place.x, place.z)) - OrbPlace.distance) < 0.01)
            // How far it is from the window's edge for the eyes, less its own half.
            let past = atan2(place.x, -place.z) - atan2(half, distance) - asin(0.17 / OrbPlace.distance)
            #expect(past > 0 && past < 0.2, "\(past)")
        }
        // Turned a little to the left, it's still at the window's right.
        let turned = OrbPlace.begin(before: self.head(at: [0, 1.6, 0], turned: 15), window: .init(right: [0.6, 1.5, -1.5], bottom: [0, 1, -1.5]))
        #expect(atan2(turned.x, -turned.z) > atan2(0.6, 1.5))
        let low = OrbPlace.begin(before: head, window: .init(right: [0.6, 1.5, -1.5], bottom: [0, 1.1, -1.5]), at: .belowWindow)
        #expect(abs(low.x) < 0.01 && low.y < 1.6 - 0.5 * OrbPlace.distance / 1.5)
    }

    @Test func beginsBeforeThePersonWithoutAWindowInView() {
        let head = head(at: [0, 1.6, 0])
        #expect(OrbPlace.begin(before: head, window: nil) == OrbPlace.ahead(of: head))
        let behind = OrbPlace.Window(right: [-0.6, 1.5, 2], bottom: [0, 1, 2])
        #expect(OrbPlace.begin(before: head, window: behind) == OrbPlace.ahead(of: head))
    }

    @Test func staysWhereItWasLeftIfThatIsAtHand() {
        #expect(OrbPlace.isAtHand([1, 1.2, 1], from: head()))
        #expect(OrbPlace.isAtHand([-0.2, 0.8, 1.6], from: head()), "It isn't there at the side")
        #expect(!OrbPlace.isAtHand([1, 1.2, 3], from: head()), "It's behind them")
        #expect(!OrbPlace.isAtHand([1, 1.2, -4], from: head()), "It's in the next room")
        #expect(!OrbPlace.isAtHand([1, 1.4, 1.8], from: head()), "It's in their face")
    }

    @Test func facesThePersonAndStandsStillForSmallSteps() {
        let place = SIMD3<Float>(0, 1, -1)
        for eyes: SIMD3<Float> in [[0, 1.4, 0], [1, 1.4, -1], [-0.5, 0.7, -2]] {
            let side = OrbPlace.facing(eyes, from: place).act([0, 0, 1])
            #expect(length(side - normalize(eyes - place)) < 0.001)
            #expect(abs(OrbPlace.facing(eyes, from: place, pitch: 0).act([0, 1, 0]).y - 1) < 0.001, "It tips over")
        }
        let ahead = OrbPlace.facing([0, 1, 0], from: place), near = OrbPlace.facing([0.05, 1, 0], from: place)
        #expect(OrbPlace.turn(ahead, to: near, isTurning: false, past: 0.1).0 == ahead)
        var (now, isTurning) = OrbPlace.turn(ahead, to: OrbPlace.facing([1, 1, 0], from: place), isTurning: false, past: 0.1)
        for _ in 0..<40 where isTurning {
            (now, isTurning) = OrbPlace.turn(now, to: OrbPlace.facing([1, 1, 0], from: place), isTurning: true, past: 0.1)
        }
        #expect(!isTurning && length(now.act([0, 0, 1]) - [sqrt(0.5), 0, sqrt(0.5)]) < 0.01)
    }

    @Test func comesFromTheWindowAndNeverNearerThanItsEnds() {
        let eyes = SIMD3<Float>(0, 1.4, 0), end = SIMD3<Float>(0.4, 1.2, -1)
        for home: SIMD3<Float> in [[0, 0.9, -1.8], [-1.6, 1, -0.9], [1.6, 1.4, 0.2]] {
            #expect(OrbJourney.comes(from: home, to: end, around: eyes))
            var journey = OrbJourney()
            let nearest = min(length(home - eyes), length(end - eyes)) - 0.001
            #expect(length(journey.place(from: home, to: end, around: eyes) - home) < 0.001)
            var last = home
            while !journey.isThere {
                journey.go(on: 1 / 90, become: 0)
                let place = journey.place(from: home, to: end, around: eyes)
                #expect(length(place - eyes) > nearest, "It flies at the person")
                #expect(length(place - last) < 0.12, "It jumps")
                last = place
            }
            #expect(last == end)
        }
        #expect(!OrbJourney.comes(from: [0, 1, 2], to: end, around: eyes), "It flies past their head")
        #expect(!OrbJourney.comes(from: [0, 1.4, -0.2], to: end, around: eyes))
    }

    @Test func meetsBeforeItIsTheOrbAndPartsAfter() {
        var journey = OrbJourney()
        #expect(journey.apart == 1 && !journey.hasMet)
        while !journey.hasMet { journey.go(on: 1 / 90, become: 0) }
        #expect(journey.apart < 0.001, "They're the orb before they meet")
        journey.arrive()
        journey.turn(toRoom: false)
        journey.go(on: 1, become: 0.8)
        #expect(journey.way == 1, "It leaves before it's the icon again")
        journey.go(on: 0.1, become: 0.4)
        journey.turn(toRoom: true)
        journey.go(on: 1, become: 0.4)
        #expect(journey.isThere, "It doesn't turn round on its way back")
        journey.turn(toRoom: false)
        journey.go(on: 1, become: 0.4)
        #expect(journey.isOver)
    }

    @Test func drawsOnlyWhatMoves() {
        func pace(_ isAway: Bool, _ moves: Bool, _ isQuick: Bool, _ distance: Float = 1, hot: Bool = false) -> OrbPace? {
            OrbPace(isAway: isAway, moves: moves, isQuick: isQuick, distance: distance, isHot: hot)
        }
        #expect(pace(true, true, true) == nil && pace(false, false, true) == nil)
        #expect(pace(false, true, true)?.interval == 0)
        #expect((pace(false, true, false)?.interval ?? 0) > 0.02)
        #expect(pace(false, true, true)?.cells == OrbBody.fine && pace(false, true, true, 3)?.cells == OrbBody.coarse)
        // The rings of a voice may be smaller than all else.
        let heard = OrbPace(moves: true, isQuick: true, isHeard: true, distance: 1, isHot: false)
        #expect(heard?.cells == OrbBody.finest)
        let hot = pace(false, true, true, hot: true)
        #expect(hot?.cells == OrbBody.coarse && (hot?.interval ?? 0) > 0.03)
    }
}

/// The orb's mesh, as the GPU makes it.
@MainActor
@Suite(.serialized)
struct OrbBodyTests {
    private struct Mesh {
        var places: [SIMD3<Float>] = []
        var normals: [SIMD3<Float>] = []
        var faces: [SIMD3<Int>] = []

        var size: SIMD3<Float> { places.reduce(-.one) { max($0, $1) } - places.reduce(.one) { min($0, $1) } }

        /// Edges that not as many faces go along one way as the other.
        var open: Int {
            var edges: [SIMD2<Int>: Int] = [:]
            for face in faces {
                for (a, b) in [(face.x, face.y), (face.y, face.z), (face.z, face.x)] {
                    edges[SIMD2(min(a, b), max(a, b)), default: 0] += a < b ? 1 : -1
                }
            }
            return edges.values.count { $0 != 0 }
        }

        /// How many bodies there are.
        var parts: Int {
            var next = Array(places.indices)
            func root(_ index: Int) -> Int {
                var index = index
                while next[index] != index {
                    next[index] = next[next[index]]
                    index = next[index]
                }
                return index
            }
            for face in faces {
                next[root(face.x)] = root(face.y)
                next[root(face.y)] = root(face.z)
            }
            return places.indices.count { next[$0] == $0 }
        }

        /// Of all faces, those that look inward.
        var turned: Int {
            faces.count {
                let (a, b, c) = (places[$0.x], places[$0.y], places[$0.z])
                let side = cross(b - a, c - a)
                return length(side) > 1e-6 && dot(side, normals[$0.x] + normals[$0.y] + normals[$0.z]) < 0
            }
        }
    }

    private static let maker = Result {
        guard let device = MTLCreateSystemDefaultDevice() else { throw CocoaError(.featureUnsupported) }
        let folder = AppFiles.folder.appending(path: "Orb")
        // Only Xcode finds what a file includes.
        var source = try String(contentsOf: folder.appending(path: "OrbBody.metal"), encoding: .utf8)
        for name in ["OrbTokens.h", "orb.shader"] {
            let part = try String(contentsOf: folder.appending(path: name), encoding: .utf8)
            source = source.replacing("#include \"\(name)\"", with: part.replacing("#pragma once", with: ""))
        }
        return (device, try OrbBody(device, library: device.makeLibrary(source: source, options: nil)))
    }

    private func mesh(_ look: OrbLook, _ life: OrbLife = .none, apart: Float = 0, cells: Int = OrbBody.fine) throws -> Mesh {
        let (device, body) = try Self.maker.get()
        let points = try #require(device.makeBuffer(length: OrbBody.points * OrbBody.Point.stride))
        let indices = try #require(device.makeBuffer(length: OrbBody.indices * 4))
        let buffer = try #require(body.queue.makeCommandBuffer())
        body.make(look, life: life, apart: apart, cells: cells, points: points, indices: indices, using: buffer)
        buffer.commit()
        buffer.waitUntilCompleted()
        let counts = body.counts.contents().bindMemory(to: UInt32.self, capacity: 2)
        let (count, all) = (Int(counts[0]), Int(counts[1]))
        try #require(count > 0 && count < OrbBody.points && all < OrbBody.indices, "\(count) points, \(all) indices")
        let numbers = points.contents().bindMemory(to: Float.self, capacity: count * 10)
        let corners = indices.contents().bindMemory(to: UInt32.self, capacity: all)
        func three(_ index: Int, _ from: Int) -> SIMD3<Float> {
            let start = index * OrbBody.Point.stride / 4 + from
            return [numbers[start], numbers[start + 1], numbers[start + 2]]
        }
        return Mesh(
            places: (0..<count).map { three($0, 0) }, normals: (0..<count).map { three($0, 3) },
            faces: stride(from: 0, to: all, by: 3).map {
                [Int(corners[$0]), Int(corners[$0 + 1]), Int(corners[$0 + 2])]
            })
    }

    private func look(_ state: OrbState, to next: OrbState? = nil, blend: Float = 0, at time: Float, level: Float = 0.5) -> OrbLook {
        var look = OrbLook()
        (look.from, look.to, look.blend) = (Float(state.rawValue), Float((next ?? state).rawValue), blend)
        look.time = time
        (look.early, look.late) = (.init(repeating: level), .init(repeating: level))
        return look
    }

    /// However loud it is, and while drops join and part.
    @Test(arguments: OrbState.allCases) func isClosedInEachState(_ state: OrbState) throws {
        for (time, cells) in [(Float(0), OrbBody.fine), (0.7, OrbBody.coarse), (1.3, OrbBody.fine)] {
            var looks = [look(state, at: time, level: 1)]
            looks += OrbState.allCases.filter { $0 != state }.map { look(state, to: $0, blend: 0.4, at: time) }
            for look in looks {
                let mesh = try mesh(look, cells: cells)
                #expect(mesh.open == 0, "It has a gap at \(time) on the way to \(look.to)")
                #expect(mesh.places.allSatisfy { abs($0).max() < OrbBody.reach - 0.02 }, "It goes beyond its room")
                #expect(mesh.turned * 100 < mesh.faces.count, "Some of it looks inward")
            }
        }
    }

    @Test func isClosedOnItsWay() throws {
        for (way, apart) in [(Float(0), Float(1)), (0, 0.5), (0, 0.1), (0, 0), (0.3, 0), (0.6, 0), (0.9, 0)] {
            var look = look(.connecting, at: 0.4)
            look.way = way
            let mesh = try mesh(look, apart: apart)
            #expect(mesh.open == 0, "At \(way), \(apart) apart")
            if apart == 1 { #expect(mesh.parts == 2, "The icon's drops aren't by themselves") }
        }
    }

    private func alive(_ state: OrbState, _ life: OrbLife, at time: Float = 0.8, level: Float = 0) -> OrbLook {
        var look = look(state, at: time, level: level)
        (look.alive, look.spin) = (1, life.spin)
        return look
    }

    /// Also with all fingers on it and shouted at.
    @Test(arguments: OrbState.allCases) func holdsTogetherWhenPlayedWith(_ state: OrbState) async throws {
        let play = OrbPlay()
        for (index, way) in [[0.0, 0, 1], [0.8, 0.6, 0], [-0.6, 0, -0.8], [0, -1, 0]].enumerated() {
            play.touch(at: [way[0] * 0.6, way[1] * 0.6], on: SIMD3(way[0], way[1], way[2]), strength: 1, time: 0.01 * Double(index))
        }
        for frame in 0..<40 {
            let time = 0.04 + Double(frame) / 60
            play.hear((0..<4).map { $0 % 2 == 0 ? 1 : -1 }, level: 1, at: time)
            if frame == 12 { play.drag(to: [0.5, 0.4], time: time) }
            if frame == 14 { play.release(at: time) }
            var life = play.life(level: 1, at: time)
            guard frame % 6 == 3 else { continue }
            await Task.yield()
            if frame > 20 { life.spin = SIMD4<Float>(simd_quatf(angle: 2, axis: normalize([1, 1, 0])).vector) }
            let mesh = try mesh(alive(state, life, level: 1), life, cells: OrbBody.finest)
            #expect(mesh.open == 0, "It has a gap after \(frame) frames")
            #expect(mesh.places.allSatisfy { abs($0).max() < OrbBody.reach - 0.02 }, "It goes beyond its room")
        }
    }

    /// How far its skin is from the middle, in a direction.
    private func far(_ mesh: Mesh, _ way: SIMD3<Float>) -> Float {
        mesh.places.max { dot(normalize($0), way) < dot(normalize($1), way) }.map(length) ?? 0
    }

    @Test func givesWayWhereItIsTouched() throws {
        let ways: [SIMD3<Double>] = [[0, 0, 1], normalize([1, 0.2, 0.1]), normalize([0.2, 0.5, -1])]
        for way in ways {
            let play = OrbPlay()
            play.touch(at: [way.x * 0.6, way.y * 0.6], on: way, strength: 1, time: 0)
            _ = play.life(level: 0, at: 0)
            let life = play.life(level: 0, at: 0.08)
            let mesh = try mesh(alive(.listening, life), life)
            let way = SIMD3<Float>(way)
            #expect(far(mesh, way) < far(mesh, -way) - 0.05, "There's no dent at \(way)")
        }
    }

    @Test func turnsItsShapeAndNotTheVoice() throws {
        var life = OrbLife.none
        life.spin = SIMD4<Float>(simd_quatf(angle: .pi / 2, axis: [0, 1, 0]).vector)
        // Muted it's flat, and now stands with its side to the person.
        let flat = try mesh(alive(.muted, life), life).size
        #expect(flat.x < flat.z * 0.35)
        // A ring in the middle, whichever way it's turned.
        for index in 40..<OrbTimes.voiceSteps { life.values[index] = 0.04 }
        let mesh = try mesh(alive(.listening, life), life)
        let ring = normalize(SIMD3<Float>(0.25, 0, 1))
        #expect(far(mesh, ring) > far(mesh, [1, 0, 0]) + 0.01)
    }

    @Test func saysItsStateByItsShape() throws {
        // Two lids, and between them the light.
        let working = try mesh(look(.working, at: 0.3)).parts
        #expect(working == 3)
        #expect(try mesh(look(.listening, at: 0.3)).parts == 1)
        let (still, loud) = (try mesh(look(.speaking, at: 0.8, level: 0)).size, try mesh(look(.speaking, at: 0.8, level: 1)).size)
        #expect(loud.max() > still.max() * 1.12, "It doesn't swing with the voice")
        let round = try mesh(look(.listening, at: 0.3, level: 0)).size
        #expect(round.max() - round.min() < 0.05 && abs(round.x - 1.2) < 0.05)
        let flat = try mesh(look(.muted, at: 0)).size
        #expect(flat.z < flat.x * 0.35)
        // Its drops come nearer and go further, and don't lie in a plane.
        #expect(try mesh(look(.connecting, at: 0)).size.z > 0.6)
    }
}
