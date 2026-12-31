import Foundation
import simd

/// Where the orb of a talk is on Apple Vision Pro.
enum OrbHome: String, Sendable {
    /// In the room, by itself. The windows of all other apps are hidden meanwhile.
    case room
    /// In a volume beside them.
    case volume
}

/// Which of the two it has, and has next time: the one the last talk was in.
struct OrbHousing: Equatable {
    private(set) var last: OrbHome
    private(set) var now: OrbHome?

    init(last: OrbHome = .room) { self.last = last }

    mutating func begin() { now = now ?? last }
    mutating func end() { now = nil }

    /// The person wants it there.
    mutating func move(to home: OrbHome) {
        guard now != nil else { return }
        (now, last) = (home, home)
    }

    /// The system had no room for it. Next time it may.
    mutating func isRefused() { if now == .room { now = .volume } }

    /// It lost the room, as with the Digital Crown. The talk goes on where the other apps are.
    mutating func losesRoom() { if now == .room { move(to: .volume) } }
}

/// Where it hangs, in metres. The system's room has its origin on the floor, with y up.
enum OrbPlace {
    enum Start { case ahead, besideWindow, belowWindow }

    /// Where a talk begins, unless the orb was left somewhere. Only here is it said.
    static let start = Start.besideWindow

    /// Of the window the talk begins in: the middle of its right and of its lower edge.
    struct Window: Equatable {
        let right, bottom: SIMD3<Float>
    }

    static func begin(before head: simd_float4x4, window: Window?, at start: Start = start) -> SIMD3<Float> {
        let ahead = ahead(of: head)
        guard let window, start != .ahead else { return ahead }
        let way = (start == .besideWindow ? window.right : window.bottom) - head.place
        let (look, flat) = (ahead - head.place, length(SIMD2(way.x, way.z)))
        guard flat > 0.3 else { return ahead }
        /// To the right of where the person looks.
        func side(_ way: SIMD3<Float>) -> Float {
            let angle = atan2(-look.z, look.x) - atan2(-way.z, way.x)
            return atan2(sin(angle), cos(angle))
        }
        var turn = side(way), height = ahead.y
        // They look elsewhere, so that it's better before them.
        guard abs(turn) < 75 * .pi / 180 else { return ahead }
        switch start {
        case .ahead: break
        // All of it is past the edge, unless that's so far that nobody would see it.
        case .besideWindow: turn = min(turn + asin(0.21 / distance), 55 * .pi / 180)
        case .belowWindow: height = max(head.place.y + (way.y / flat - 0.15) * distance, head.place.y - 0.75)
        }
        let on = simd_quatf(angle: -turn, axis: [0, 1, 0]).act(normalize(SIMD3(look.x, 0, look.z))) * distance
        return [head.place.x + on.x, height, head.place.z + on.z]
    }

    /// Further than an arm, as eyes tire from what's nearer than a metre.
    static let distance: Float = 1.1
    static let below: Float = 0.17
    /// From where the person is, one that was left in the room is still at hand.
    private static let reach: ClosedRange<Float> = 0.4...3
    /// It's to the side at most, not behind them.
    private static let side: Float = 80 * .pi / 180
    private static let steepest: Float = 25 * .pi / 180

    /// - Parameter head: where it is, looking along -z.
    static func ahead(of head: simd_float4x4) -> SIMD3<Float> {
        let look = -head.axis(2)
        var level = SIMD3(look.x, 0, look.z)
        if length(level) < 0.2 {
            // Straight down or up, the top of the head says where ahead is.
            let top = head.axis(1) * (look.y < 0 ? 1 : -1)
            level = SIMD3(top.x, 0, top.z)
        }
        guard length(level) > 0 else { return head.place + [0, -below, -distance] }
        let pitch = min(steepest, max(-steepest, asin(min(1, max(-1, look.y)))))
        return head.place + (normalize(level) * cos(pitch) + [0, sin(pitch), 0]) * distance - [0, below, 0]
    }

    /// Whether it goes on where it was left, or comes to where the person is now.
    static func isAtHand(_ place: SIMD3<Float>, from head: simd_float4x4) -> Bool {
        let way = place - head.place
        guard reach.contains(length(way)) else { return false }
        let look = -head.axis(2)
        let flat = (SIMD2(way.x, way.z), SIMD2(look.x, look.z))
        guard length(flat.0) > 0.01, length(flat.1) > 0.01 else { return true }
        return dot(normalize(flat.0), normalize(flat.1)) > cos(side)
    }

    /// Turned to the person: around the upright axis, and by `pitch` of the way up or down.
    static func facing(_ eyes: SIMD3<Float>, from place: SIMD3<Float>, pitch: Float = 1) -> simd_quatf {
        let way = eyes - place
        let flat = length(SIMD2(way.x, way.z))
        guard flat > 0.01 else { return simd_quatf(ix: 0, iy: 0, iz: 0, r: 1) }
        return simd_quatf(angle: atan2(way.x, way.z), axis: [0, 1, 0])
            * simd_quatf(angle: -atan2(way.y, flat) * pitch, axis: [1, 0, 0])
    }

    /// It stands still while the person only moves a little, and turns after them otherwise.
    static func turn(_ now: simd_quatf, to goal: simd_quatf, isTurning: Bool, past: Float) -> (simd_quatf, isTurning: Bool) {
        let away = abs((now.inverse * goal).angle)
        let left = min(away, 2 * .pi - away)
        guard left > (isTurning ? 0.004 : 0.10) else { return (now, false) }
        return (simd_slerp(now, goal, 1 - exp(-past / 0.25)), true)
    }
}

extension simd_float4x4 {
    fileprivate func axis(_ index: Int) -> SIMD3<Float> { SIMD3(self[index].x, self[index].y, self[index].z) }
    var place: SIMD3<Float> { SIMD3(self[3].x, self[3].y, self[3].z) }
}

/// The way from the button in the window to where the orb hangs, and back. The icon's two drops
/// go it each by itself, and meet at its end; what becomes of them there is `OrbMemory.way`.
struct OrbJourney: Equatable {
    /// How far it is, from 0 to 1.
    private(set) var way = 0.0
    private(set) var isHere = true

    private static let there = 1.0, back = 0.7
    /// From here on they're one, and become the orb.
    private static let met = 0.9

    /// Whether it's time for them to be the orb.
    var hasMet: Bool { isHere && way >= Self.met }
    var isOver: Bool { !isHere && way == 0 }
    var isThere: Bool { isHere && way == 1 }

    mutating func turn(toRoom isHere: Bool) { self.isHere = isHere }
    mutating func arrive() { way = 1 }

    /// - Parameter become: how far they're the orb. It's the icon again before it goes back.
    mutating func go(on past: Double, become: Double) {
        guard isHere || become < 0.5 else { return }
        way = min(1, max(0, way + (isHere ? past / Self.there : -past / Self.back)))
    }

    /// How far the two are from meeting.
    var apart: Double { 1 - Self.smooth((way - 0.35) / (Self.met - 0.35)) }
    /// As large as the button's sign, out of which it comes.
    var size: Double { (0.14 + 0.86 * Self.smooth(way)) * Self.smooth(way / 0.12) }

    /// Around the person, and never nearer than either end.
    /// - Parameter home: nil if they meet where it hangs.
    func place(from home: SIMD3<Float>?, to end: SIMD3<Float>, around eyes: SIMD3<Float>) -> SIMD3<Float> {
        guard let home, way < 1 else { return end }
        let (a, b) = (home - eyes, end - eyes)
        let (near, far) = (length(a), length(b))
        guard near > 0.01, far > 0.01 else { return end }
        let turn = simd_quatf(from: a / near, to: b / far)
        let share = Float(Self.smooth(way))
        let on = simd_slerp(simd_quatf(ix: 0, iy: 0, iz: 0, r: 1), turn, share).act(a / near)
        return eyes + on * (near + (far - near) * share)
    }

    /// The window may be behind the person by now, or right before their eyes.
    static func comes(from home: SIMD3<Float>, to end: SIMD3<Float>, around eyes: SIMD3<Float>) -> Bool {
        let (a, b) = (home - eyes, end - eyes)
        guard length(a) > 0.5, length(a) < 6, length(b) > 0.3 else { return false }
        return dot(normalize(a), normalize(b)) > cos(100 * .pi / 180)
    }

    private static func smooth(_ x: Double) -> Double {
        let x = min(1, max(0, x))
        return x * x * (3 - 2 * x)
    }
}

/// How often and how finely the orb is made anew, so that it stays cool.
struct OrbPace: Equatable {
    let cells: Int
    /// Between two of its frames, in seconds; 0 for each the display has.
    let interval: Double

    /// Nil while there's nothing to be made.
    /// - Parameters:
    ///   - isQuick: whether it's on its way, or changes, speaks or turns, and not only breathes.
    ///   - isHeard: whether a voice runs over it, whose rings may be small.
    ///   - distance: from the eyes, in metres, for one as large as at first.
    init?(isAway: Bool = false, moves: Bool, isQuick: Bool, isHeard: Bool = false, distance: Float, isHot: Bool) {
        guard !isAway, moves else { return nil }
        cells = isHot || distance > 2.2 ? OrbBody.coarse : isHeard ? OrbBody.finest : OrbBody.fine
        interval = isHot ? 1 / 30 : isQuick ? 0 : 1 / 45
    }
}
