import Foundation
import simd

/// What `Sign.metal` draws: the same as `Pose` there.
struct SignPose: Equatable {
    /// One pixel, and how far the picture goes from its middle; both in the shader's units.
    var room = SIMD2<Float>(0, 0)
    /// The light in the eye: how high and how large, and how far there's an eye at all.
    var light = SIMD4<Float>(0, 0, 0.175, 1)
    /// How far the two are one stream, how far each drop has its own light side, and how much they
    /// run into each other.
    var flow = SIMD4<Float>()
    /// Where each is, its radius, and where its green begins, in radii.
    var drops: [SIMD4<Float>] = []

    static let most = 8
}

/// The two drops of the app's icon, on their way to what the thread does. Each number glides from
/// wherever it is, so another state may come at any moment.
struct SignDrops {
    /// Goes to where it's sent and stops there without swinging over.
    struct Glide: Equatable {
        var x: Double
        var speed = 0.0
        let pace: Double
        private(set) var isThere = true

        init(_ x: Double, pace: Double = 14) { (self.x, self.pace) = (x, pace) }

        mutating func step(to goal: Double, _ past: Double) {
            let away = x - goal, push = speed + pace * away, left = exp(-pace * past)
            x = goal + (away + push * past) * left
            speed = (speed - push * pace * past) * left
            isThere = abs(x - goal) < 0.002 && abs(speed) < 0.02
            if isThere { (x, speed) = (goal, 0) }
        }
    }

    /// The icon's own, as in `orb.shader`.
    private static let apart = 0.234, radius = 0.52, light = 0.175
    /// From one swell of an answer to the next.
    private static let gap = 0.56
    /// Once round in six seconds.
    private static let turning = 2 * Double.pi / 6

    private var apart = Glide(Self.apart), radius = Glide(Self.radius), light = Glide(Self.light)
    private var turn = Glide(0, pace: 9)
    private var knock = Glide(0, pace: 34), knocking = 0.0
    /// How far they're the icon's two, there's an eye between them, and they're one stream.
    private var pair = Glide(1, pace: 15), eye = Glide(1, pace: 18), stream = Glide(0)
    private var x = [Glide](repeating: Glide(0, pace: 16), count: SignCourse.most)
    private var y = [Glide](repeating: Glide(0, pace: 16), count: SignCourse.most)
    private var size = [Glide](repeating: Glide(0, pace: 20), count: SignCourse.most)
    private var dip = Glide(0, pace: 34), dipping = 0.0
    private var run = Glide(0, pace: 5)
    /// The swells of the answer: the first of them, how many there were before the next, and how
    /// large the last ones are.
    private var first = 0, swells = 0, sizes: [Double] = []
    private var keys = 0, begun = 0, calls = 0
    private var doing = SignCourse.Doing.rest

    /// As it is once nothing moves any more.
    init(at course: SignCourse) {
        begin(course)
        for _ in 0..<60 { step(course, 0.1) }
        // Lying down it's nothing else, also as a still.
        if course.doing == .thinking { turn.x = -.pi / 2 }
    }

    /// From here on it follows another course, from wherever it is.
    mutating func begin(_ course: SignCourse) {
        (keys, begun, calls, swells) = (course.keys, course.begun, course.calls, course.swells - course.sizes.count)
        first = swells
    }

    /// Whether another picture would be the same.
    var isStill: Bool {
        doing != .thinking && knocking == 0 && dipping == 0
            && ([apart, radius, light, turn, knock, pair, eye, stream, dip, run] + x + y + size).allSatisfy(\.isThere)
    }

    /// Whether it only turns, which takes fewer pictures.
    var isTurning: Bool { doing == .thinking && pair.isThere && apart.isThere && radius.isThere }

    /// For Reduce Motion: what happens leaves no trace in the next picture.
    static func still(of course: SignCourse) -> SignDrops {
        var course = course
        if course.doing == .writing { course = SignCourse(.init(isWorking: true, answer: ""), at: 0) }
        return SignDrops(at: course)
    }

    private static func places(_ calls: Int) -> [SIMD3<Double>] {
        switch calls {
        case 0: [[0, 0, 0.36], [0, 0, 0.36]]
        case 1: [[0, 0, 0.56], [0, 0, 0.56]]
        case 2: [[-0.31, 0.27, 0.36], [0.31, -0.27, 0.36]]
        case 3: [[-0.37, -0.22, 0.32], [0.37, -0.22, 0.32], [0, 0.40, 0.32]]
        default: [[-0.34, -0.34, 0.29], [0.34, -0.34, 0.29], [-0.34, 0.34, 0.29], [0.34, 0.34, 0.29]]
        }
    }

    mutating func step(_ course: SignCourse, _ past: Double) {
        let isTyping = course.doing == .typing, isWriting = course.doing == .writing
        let isPair = course.doing == .rest || isTyping || course.doing == .thinking

        // Yours knocks at the other once for each key.
        if course.keys != keys, isTyping { knocking = 0.07 }
        keys = course.keys
        knock.step(to: knocking > 0 ? 1 : 0, past)
        knocking = max(0, knocking - past)

        // A call that takes the place of another has to be seen as one more.
        if course.begun != begun, course.doing == .calling, calls > 0, course.calls <= calls { dipping = 0.09 }
        (begun, calls) = (course.begun, course.calls)
        dip.step(to: dipping > 0 ? 1 : 0, past)
        dipping = max(0, dipping - past)

        if course.doing == .thinking {
            turn.x -= past * Self.turning
            turn.speed = 0
        } else if isPair {
            // On to the next time they stand upright, whichever is nearer.
            let round = 2 * Double.pi
            turn.x = turn.x.remainder(dividingBy: round)
            turn.step(to: 0, past)
        } else if pair.x < 0.2 {
            // Nobody sees which way they stood.
            turn = Glide(0, pace: 9)
        }

        apart.step(to: isTyping ? 0.40 : Self.apart, past)
        radius.step(to: isTyping ? 0.385 : Self.radius, past)
        light.step(to: isTyping ? 0 : Self.light, past)
        pair.step(to: isPair ? 1 : 0, past)
        eye.step(to: isPair ? 1 : 0, past)
        stream.step(to: isWriting ? 1 : 0, past)
        let places = Self.places(course.calls)
        for i in 0..<SignCourse.most {
            var goal = i < places.count ? places[i] : .zero
            if isWriting { goal = i < 2 ? [i == 0 ? -0.74 : 0.74, 0, 0.10] : .zero }
            x[i].step(to: goal.x, past)
            y[i].step(to: goal.y, past)
            size[i].step(to: goal.z, past)
        }
        if isWriting, doing != .writing, stream.x < 0.3 {
            // An answer begins with its own words.
            first = swells
            run.x = Double(first) * Self.gap
        }
        (swells, sizes, doing) = (course.swells, course.sizes, course.doing)
        run.step(to: Double(swells) * Self.gap, past)
    }

    func pose(side: Double, points: Double) -> SignPose {
        let way = pair.x, isCall = (1 - way) * (1 - stream.x)
        let up = SIMD2(-sin(turn.x), cos(turn.x))
        func drop(_ i: Int, _ from: SIMD2<Double>, green: Double) -> SIMD4<Float> {
            let own = size[i].x * (1 - 0.3 * dip.x * isCall)
            let place = from * way + SIMD2(x[i].x, y[i].x) * (1 - way)
            return SIMD4<Float>(SIMD4<Double>(place.x, place.y, radius.x * way + own * (1 - way), green * way))
        }
        var drops = [
            drop(0, up * apart.x, green: -1.3), drop(1, -up * (apart.x - knock.x * 0.17), green: 1.3),
        ]
        for i in 2..<SignCourse.most where size[i].x * (1 - way) > 0.01 { drops.append(drop(i, .zero, green: 0)) }
        let middle = (drops[0] + drops[1]) / 2
        if stream.x > 0.05 {
            for (i, size) in sizes.reversed().enumerated() where drops.count < SignPose.most && swells - i > first {
                // Each comes in on the left, and moves on with the next.
                let place = run.x - Double(swells - 1 - i) * Self.gap - 0.82
                guard abs(place) < 0.75 else { continue }
                let there = min(1, (0.75 - abs(place)) / 0.25) * stream.x
                drops.append(SIMD4<Float>(SIMD4<Double>(place, 0, 0.08 + (0.20 + 0.18 * size) * there, 0)))
            }
        }
        let eyes = min(1, max(0, eye.x))
        // As yours touches the other, the eye lights up.
        let lit = (light.x + 0.085 * knock.x * (1 - light.x / Self.light)) * eyes
        let joins = 0.10 * min(1, 4 * way * (1 - way)) + 0.10 * stream.x + 0.06 * (1 - way)
        let half = points / Self.pictureSide / 1.2
        return SignPose(
            room: SIMD2(Float(2 * half / side), Float(half)), light: SIMD4(middle.x, middle.y, Float(lit), Float(eyes)),
            flow: SIMD4<Float>(SIMD4<Double>(stream.x, 1 - way, joins, 0)),
            drops: drops)
    }

    /// How large `TalkSign` is, in points.
    static let pictureSide = 26.0
}
