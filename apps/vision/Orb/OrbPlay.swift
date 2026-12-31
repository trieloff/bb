import Foundation
import Observation
import simd

/// What the voice and the fingers do to the orb at one moment, as the shader takes it.
struct OrbLife: Equatable {
    /// The voice's heights, the newest first, and then six numbers for each touch: its place on
    /// the ball, how deep the dent is, how far its wave is, and how high that.
    var values: [Float]
    /// How far it's turned, as a quaternion.
    var spin: SIMD4<Float>

    /// Whether a voice still runs over it.
    var isHeard: Bool { values.prefix(OrbTimes.voiceSteps).contains { abs($0) > 0.0005 } }

    static let none = OrbLife(
        values: .init(repeating: 0, count: OrbTimes.voiceSteps + OrbTimes.touches * 6), spin: [0, 0, 0, 1])
}

/// Hears, gives way and spins. It only knows places on the picture, from -1 to 1 with y up, and
/// times in seconds, so it's the same wherever the orb is drawn.
@MainActor
@Observable
final class OrbPlay {
    /// Whether it still moves from a touch, and has to be drawn for that.
    private(set) var isMoving = false

    @ObservationIgnored private var voice = OrbVoice()
    @ObservationIgnored private var dents: [Dent] = []
    @ObservationIgnored private var held: Int?
    @ObservationIgnored private var turn = OrbTurn()
    @ObservationIgnored private var last: Double?

    /// How large the ball is that one touches; `BALL` in the shader.
    nonisolated static let ball = 0.6

    // MARK: - The voice

    /// - Parameter wave: what the microphone heard since the last time, the oldest first.
    func hear(_ wave: [Double], level: Double, at time: Double) { voice.hear(wave, level: level, at: time) }

    // MARK: - Fingers

    /// - Parameters:
    ///   - way: where it's touched as seen from its middle, if it's a body with sides and a back.
    ///   - strength: from 0, hardly touched, to 1.
    func touch(at place: SIMD2<Double>, on way: SIMD3<Double>? = nil, strength: Double, time: Double) {
        let onBall = way ?? Self.onBall(place)
        var dent = Dent(place: onBall)
        // One that's there already gives way further.
        if let index = dents.firstIndex(where: { simd_distance($0.place, onBall) < 0.35 }) {
            dent.depth = dents[index].depth
            dent.speed = dents[index].speed
        }
        dent.push(strength)
        if dents.count == OrbTimes.touches {
            let faintest = dents.indices.min { dents[$0].strength < dents[$1].strength }
            if let faintest { dents.remove(at: faintest) }
        }
        dents.append(dent)
        held = dents.count - 1
        turn.hold(at: place, time: time)
        isMoving = true
    }

    func drag(to place: SIMD2<Double>, on way: SIMD3<Double>? = nil, time: Double) {
        guard let held, dents.indices.contains(held) else { return }
        dents[held].place = way ?? Self.onBall(place)
        turn.drag(to: place, time: time)
    }

    func release(at time: Double) {
        if let held, dents.indices.contains(held) { dents[held].target = 0 }
        held = nil
        turn.release(at: time)
    }

    /// As it is without anybody.
    func rest() {
        (dents, held, last) = ([], nil, nil)
        turn = OrbTurn()
        voice = OrbVoice()
        isMoving = false
    }

    /// The place on the front of the ball under one on the picture, as in the shader.
    private static func onBall(_ place: SIMD2<Double>) -> SIMD3<Double> {
        let s = place / ball
        let r = min(simd_length(s), 1)
        return simd_normalize(SIMD3(s.x, s.y, (1.05 - r * r).squareRoot()))
    }

    // MARK: - Each frame

    /// - Parameter level: how loud the person is, for a page that sends no wave.
    func life(level: Double, at time: Double) -> OrbLife {
        voice.fill(level: level, until: time)
        if isMoving { move(to: time) }
        var values = voice.heights(at: time)
        for index in 0..<OrbTimes.touches {
            values += index < dents.count ? dents[index].values : [0, 0, 0, 0, 0, 0]
        }
        return OrbLife(values: values, spin: SIMD4<Float>(turn.turned.vector))
    }

    /// In steps so small that nothing builds up, however long a frame takes.
    private func move(to time: Double) {
        var past = min(0.1, max(0, time - (last ?? time)))
        last = time
        while past > 0 {
            let step = min(past, 1 / 240)
            past -= step
            for index in dents.indices { dents[index].move(step) }
            turn.move(step, at: time)
        }
        if held == nil, dents.allSatisfy(\.isGone) { dents = [] }
        guard held == nil, dents.isEmpty, turn.isHome else { return }
        turn = OrbTurn()
        last = nil
        // Not while a view asks for its frame.
        Task { if self.held == nil, self.dents.isEmpty, self.turn.isHome { self.isMoving = false } }
    }
}

/// Where a finger is or was: the skin swings there, and a wave runs from it.
private struct Dent {
    var place: SIMD3<Double>
    /// How deep, and how deep the finger wants it.
    var depth = 0.0
    var target = 0.0
    var speed = 0.0
    private var age = 0.0
    private var swell = 0.0

    init(place: SIMD3<Double>) { self.place = place }

    private static let pace = 2 * Double.pi * OrbTimes.swing

    mutating func push(_ strength: Double) {
        let strength = 0.4 + 0.6 * min(1, max(0, strength))
        target = OrbTimes.depth * strength * 0.75
        // It gives way at once, not only once the finger has waited.
        speed = min(speed + OrbTimes.depth * strength * Self.pace, OrbTimes.depth * Self.pace * 1.6)
        swell = OrbTimes.wave * strength
    }

    mutating func move(_ step: Double) {
        speed += (Self.pace * Self.pace * (target - depth) - 2 * OrbTimes.damping * Self.pace * speed) * step
        depth = min(1.5 * OrbTimes.depth, max(-OrbTimes.depth, depth + speed * step))
        age += step
    }

    private var height: Double { swell * exp(-age / OrbTimes.waveFades) }
    var strength: Double { abs(depth) + abs(speed) / Self.pace + height + target }
    var isGone: Bool { target == 0 && strength < 0.0012 }
    var values: [Float] {
        [place.x, place.y, place.z, depth, OrbTimes.waveSpeed * age, height].map { Float($0) }
    }
}

/// How far it's turned, and how fast it goes on.
struct OrbTurn {
    private(set) var turned = simd_quatd(ix: 0, iy: 0, iz: 0, r: 1)
    /// Around which axis, in radians a second.
    private(set) var speed = SIMD3<Double>()
    private var finger: (place: SIMD2<Double>, time: Double)?

    mutating func hold(at place: SIMD2<Double>, time: Double) { finger = (place, time) }

    /// What's under the finger stays there.
    mutating func drag(to place: SIMD2<Double>, time: Double) {
        guard let from = finger else { return }
        let step = simd_quatd(from: Self.grip(from.place), to: Self.grip(place))
        turned = simd_normalize(step * turned)
        let past = max(time - from.time, 1 / 240)
        speed += (Self.vector(step) / past - speed) * (1 - exp(-past / 0.03))
        finger = (place, time)
    }

    mutating func release(at time: Double) {
        // One that waited before letting go doesn't flick.
        if let finger, time - finger.time > 0.08 { speed = .zero }
        finger = nil
        let most = OrbTimes.mostSpin
        if simd_length(speed) > most { speed *= most / simd_length(speed) }
    }

    mutating func move(_ step: Double, at time: Double) {
        guard finger == nil else {
            // A finger stops it.
            speed *= exp(-step / 0.05)
            return
        }
        speed *= exp(-step / OrbTimes.runsOn)
        // Once it's slow it finds back, without swinging beyond.
        let slow = 1 - min(1, max(0, (simd_length(speed) - 0.5) / 2.5))
        let pull = 5 / OrbTimes.home
        speed -= (pull * pull * Self.vector(turned) + 2 * pull * speed) * slow * step
        let pace = simd_length(speed)
        if pace > 1e-9 { turned = simd_normalize(simd_quatd(angle: pace * step, axis: speed / pace) * turned) }
    }

    var isHome: Bool { finger == nil && simd_length(speed) < 0.02 && simd_length(Self.vector(turned)) < 0.008 }

    /// A ball under the finger, that goes on flat beside it.
    private static func grip(_ place: SIMD2<Double>) -> SIMD3<Double> {
        let s = place / OrbPlay.ball
        let r = simd_length_squared(s)
        return simd_normalize(SIMD3(s.x, s.y, r < 0.5 ? (1 - r).squareRoot() : 0.5 / r.squareRoot()))
    }

    /// The shorter way round.
    private static func vector(_ turn: simd_quatd) -> SIMD3<Double> {
        let q = turn.real < 0 ? simd_quatd(vector: -turn.vector) : turn
        let sine = simd_length(q.imag)
        return sine < 1e-9 ? .zero : q.imag / sine * 2 * atan2(sine, q.real)
    }
}

/// Makes ripples of a voice. A height for each hundredth of a second or so lies on a tape that
/// runs from the edge of the orb to its middle. A loud sound makes high rings, a low one wide
/// ones, a whistle fine ones, and a "p" a single one.
struct OrbVoice {
    /// Steps of the tape in a second.
    static let rate = Double(OrbTimes.voiceSteps - 1) / OrbTimes.voiceTravel

    private var tape = [Double](repeating: 0, count: 256)
    /// The step that's written next.
    private var end = 0
    private var turn = 0.0
    private var loud = 0.0
    private var fine = 0.4
    private var heardAt: Double?

    /// - Parameter wave: from -1 to 1, the oldest first.
    mutating func hear(_ wave: [Double], level: Double, at time: Double) {
        guard !wave.isEmpty else { return }
        let past = heardAt.map { time - $0 } ?? 0.07
        heardAt = time
        let start = time - (past > 0 && past < 0.25 ? past : 0.07)
        let sizes = wave.map(abs)
        let most = sizes.max() ?? 0
        let mean = sizes.reduce(0, +) / Double(sizes.count)
        let power = (wave.reduce(0) { $0 + $1 * $1 } / Double(wave.count)).squareRoot()
        let volume = min(1, max(level, power * 1.6))
        if most > 0.02, volume > 0.03 {
            // A whistle is even, and quick. A voice comes in thrusts.
            let turns = zip(wave, wave.dropFirst()).count { $0 * $1 < 0 }
            let quick = Self.smooth(Double(turns) / Double(wave.count - 1), 0.12, 0.6)
            let even = Self.smooth(mean / most, 0.72, 0.95)
            fine += (min(1, 0.15 * quick + 0.85 * even) - fine) * 0.7
        } else if volume > 0.15 {
            // Averages of something so high are nothing.
            fine += (1 - fine) * 0.7
        }
        let last = Int((time * Self.rate).rounded(.down))
        skip(to: min(last, Int((start * Self.rate).rounded(.down))))
        let width = Double(wave.count) / max(1, (time - start) * Self.rate)
        while end < last {
            let middle = (Double(end) / Self.rate - start) / (time - start) * Double(wave.count)
            let from = min(wave.count - 1, max(0, Int(middle - width / 2)))
            let part = sizes[from...min(wave.count - 1, max(from, Int(middle + width / 2)))]
            let share = most > 0.02 ? (part.reduce(0, +) / Double(part.count)) / max(mean, 0.4 * most) : volume > 0.15 ? 1 : 0
            write(min(1, volume * share))
        }
    }

    /// Goes on with the level where there's no wave.
    mutating func fill(level: Double, until time: Double) {
        if let heardAt, time - heardAt < 0.4 { return }
        let last = Int((time * Self.rate).rounded(.down))
        skip(to: last - 12)
        while end < last {
            // Never quite the same, as a voice isn't.
            let t = Double(end) / Self.rate
            fine = 0.36 + 0.22 * sin(5.1 * t) * sin(2.3 * t + 1)
            write(level * (0.75 + 0.25 * sin(21 * t + 2 * sin(3.7 * t))))
        }
    }

    /// Nothing was heard until then.
    private mutating func skip(to step: Int) {
        if step - end > tape.count { end = step - tape.count }
        while end < step { write(0) }
    }

    private mutating func write(_ volume: Double) {
        let wanted = volume < 0.04 ? 0 : volume
        // A sound out of the silence begins with a crest.
        if wanted > 0.1, loud < 0.05 { turn = 0.12 }
        loud += (wanted - loud) * (wanted > loud ? 0.7 : 0.4)
        let ring = OrbTimes.lowRing + (OrbTimes.highRing - OrbTimes.lowRing) * fine
        let height = OrbTimes.lowHeight + (OrbTimes.highHeight - OrbTimes.lowHeight) * fine
        turn += 1 / ring
        tape[end % tape.count] = loud < 0.01 ? 0 : height * pow(loud, 0.7) * sin(2 * .pi * turn)
        end += 1
    }

    /// From the edge to the middle.
    func heights(at time: Double) -> [Float] {
        let now = (time - OrbTimes.voiceDelay) * Self.rate
        return (0..<OrbTimes.voiceSteps).map { ago in
            let place = now - Double(ago), step = Int(place.rounded(.down))
            let part = place - Double(step)
            return Float(height(step) * (1 - part) + height(step + 1) * part)
        }
    }

    private func height(_ step: Int) -> Double {
        // The metal can't be bent sharper than this.
        (written(step - 1) + written(step + 1)) * 0.25 + written(step) * 0.5
    }

    private func written(_ step: Int) -> Double {
        step >= 0 && step < end && step > end - tape.count ? tape[step % tape.count] : 0
    }

    private static func smooth(_ x: Double, _ low: Double, _ high: Double) -> Double {
        let x = min(1, max(0, (x - low) / (high - low)))
        return x * x * (3 - 2 * x)
    }
}
