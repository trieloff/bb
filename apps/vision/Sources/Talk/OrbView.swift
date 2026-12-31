import SwiftUI

/// Keeps the last levels, so that the wave can travel, and what the orb comes from.
@MainActor
final class OrbMemory {
    struct Step {
        /// The state it comes from, the one it goes to, and how far it is, from 0 to 1.
        var from: OrbState
        var to: OrbState
        var blend = 0.0
        /// The level now, and at the seven moments before.
        var levels = [Float](repeating: 0, count: 8)
    }

    private var levels = [Float](repeating: 0, count: 8)
    private var shown = 0.0
    private var last = 0.0
    private var kept = 0.0
    private var from: OrbState?
    private var to: OrbState?
    private var melted = 1.0
    /// All orbs of a talk have the same time, so that one takes over from another unseen.
    let began = Date.now
    /// What the person's voice and fingers do to it.
    let play = OrbPlay()

    struct Mirror {
        var before: OrbSubject?
        var now: OrbSubject?
        /// How far it is from the one to the other, from 0 to 1.
        var melt = 1.0
        /// Both pictures in one, made once for the two.
        var pair: Image?
    }

    private var mirror: Mirror?
    private var turned = 0.0
    private static let pouring = 1.1

    /// What the metal mirrors. The first is there at once, and any other pours in once the one
    /// before it has. Without motion, all are there at once.
    func mirror(_ subject: OrbSubject?, at time: Double, isCalm: Bool = false) -> Mirror {
        guard var mirror, !isCalm else {
            if let mirror, mirror.now == subject, mirror.melt == 1 { return mirror }
            let new = Mirror(now: subject, pair: Self.pair(nil, subject))
            self.mirror = new
            return new
        }
        if mirror.now != subject, mirror.melt == 1 {
            mirror = Mirror(before: mirror.now, now: subject, melt: 0, pair: Self.pair(mirror.now, subject))
            turned = time
        }
        if mirror.melt < 1 {
            let x = min(1, max(0, (time - turned) / Self.pouring))
            mirror.melt = x * x * (3 - 2 * x)
        }
        self.mirror = mirror
        return mirror
    }

    private static func pair(_ before: OrbSubject?, _ now: OrbSubject?) -> Image? {
        OrbSubject.pair(before, now).map { Image(decorative: $0, scale: 1) }
    }

    private var way: Double?
    /// When it was last asked for its way; nil before it sets out.
    private var moved: Double?
    private var held = OrbState.connecting

    /// How far it is from the app's icon, from 0 to 1. It turns round wherever it is.
    func way(_ arrival: OrbArrival?, _ state: OrbState, at time: Double) -> Double {
        guard let arrival else { return 1 }
        let isTalking = state != .connecting && state != .over
        // While it rests or the app is away nobody asks, and it doesn't move.
        let past = min(0.1, max(0, time - (moved ?? time)))
        moved = max(moved ?? time, time)
        guard let way else {
            // It has nothing to show if the talk is there already.
            let first = arrival.isHere && arrival.kind == .meets && isTalking ? 1.0 : 0
            self.way = first
            return first
        }
        let seconds =
            !arrival.isHere ? arrival.kind.back
            : arrival.kind == .meets && isTalking ? OrbWay.givesWay : arrival.kind.there
        let next = min(1, max(0, way + (arrival.isHere ? past : -past) / seconds))
        self.way = next
        return next
    }

    /// On its way back it stays what it was: the talk is over by then. On its way there it's
    /// connecting until there is one.
    func shown(_ state: OrbState, _ arrival: OrbArrival?) -> OrbState {
        if arrival?.isHere != false, state != .over { held = state }
        guard let arrival else { return state }
        return arrival.isHere && state != .over ? state : held
    }

    /// Before it comes out of the icon, or goes back into it.
    func stand(isHere: Bool) {
        (way, moved) = (isHere ? 1 : 0, nil)
        if !isHere {
            (from, to, held) = (nil, nil, .connecting)
            play.rest()
        }
    }

    /// It's at the end of its way.
    func arrive(isHere: Bool) { way = isHere ? 1 : 0 }

    /// It melts from what is on the screen: back the way it came, or else on to the end, only
    /// faster, and from there to what it is by then.
    func step(to state: OrbState, level: Double, at time: Double) -> Step {
        // The first one comes from nowhere.
        var (from, to) = (from ?? state, to ?? state)
        if state != to, melted < 1, state == from { (from, to, melted) = (to, from, 1 - melted) }
        let past = min(0.1, max(0, time - last))
        last = time
        // Up fast, down slowly.
        shown += (level - shown) * (1 - exp(-past / (level > shown ? 0.06 : 0.22)))
        if time - kept >= 0.045 {
            kept = time
            levels = [Float(shown)] + levels.dropLast()
        }
        levels[0] = Float(shown)
        if melted < 1 { melted = min(1, melted + past / (to == state ? 0.45 : 0.15)) }
        if melted == 1 {
            from = to
            if state != to { (to, melted) = (state, 0) }
        }
        (self.from, self.to) = (from, to)
        return Step(
            from: from, to: to, blend: from == to ? 0 : melted * melted * (3 - 2 * melted), levels: levels)
    }
}

/// How the orb comes out of the app's icon, and goes back into it.
struct OrbArrival: Equatable {
    let kind: OrbWay
    /// Whether it's to be the orb, rather than the icon's sign. It may change at any moment.
    var isHere: Bool
    /// How large the sign is, in points, as small ones are drawn without a glow.
    var from: Double
}

/// The sign of a talk: a drop of liquid metal whose skin is the waveform. `Orb` beside
/// `Sources` has its shapes and times. VoiceOver leaves it out, so whoever shows it says
/// the state as a word.
struct OrbView: View {
    @Environment(\.accessibilityReduceMotion) private var isStill
    @Environment(\.scenePhase) private var phase
    let state: OrbState
    /// In points; says what is left out.
    let side: Double
    /// What the talk is about, which the metal mirrors; the icon's light without anything.
    var subject: OrbSubject?
    /// Out of the app's icon and back. With one it fills the room it's given, so that this can
    /// grow meanwhile.
    var arrival: OrbArrival?
    /// The talk's, for all of its orbs.
    let memory: OrbMemory
    /// Of whoever is heard, from 0 to 1. Read in each frame, so that nothing else is laid out again.
    let level: @MainActor () -> Double

    /// What it came to rest in. It isn't drawn again until there's something else.
    @State private var rested: Rest?
    /// Without motion: whether the orb has taken the place of the icon's sign.
    @State private var isIn = false

    private struct Rest: Equatable {
        let state: OrbState
        let isHere: Bool
    }

    private var isHere: Bool { arrival?.isHere ?? true }

    var body: some View {
        if isStill {
            still
        } else {
            let goal = Rest(state: state, isHere: isHere)
            let isAtRest = rested == goal
            let isAway = phase == .background
            // Only as large as this can one touch it, and it answers at once.
            let isPlayed = side >= 32 && memory.play.isMoving
            TimelineView(.animation(minimumInterval: isPlayed ? 1 / 60 : 1 / 30, paused: isAtRest && !isPlayed || isAway)) { now in
                let time = now.date.timeIntervalSince(memory.began)
                let shown = memory.shown(state, arrival)
                OrbPicture(
                    side: side,
                    step: isAtRest
                        ? .init(from: shown, to: shown) : memory.step(to: shown, level: isAway ? 0 : level(), at: time),
                    time: time, mirror: memory.mirror(subject, at: time),
                    life: side >= 32 ? memory.play.life(level: isAway ? 0 : level(), at: time) : nil, arrival: arrival,
                    way: isAtRest ? (isHere ? 1 : 0) : memory.way(arrival, state, at: time))
            }
            .task(id: goal) {
                rested = nil
                guard !state.moves || !isHere else { return }
                try? await Task.sleep(for: .seconds(max(0.8, (arrival?.kind.there ?? 0) + 0.2)))
                if !Task.isCancelled { rested = goal }
            }
        }
    }

    /// Without motion, one fades into the other.
    private var still: some View {
        let shown = memory.shown(state, arrival)
        let mirror = memory.mirror(subject, at: 0, isCalm: true)
        func picture(_ way: Double) -> some View {
            OrbPicture(
                side: side, step: .init(from: shown, to: shown, levels: .init(repeating: 0.5, count: 8)),
                time: shown.loop * shown.still, mirror: mirror, arrival: arrival, way: way)
        }
        return ZStack {
            picture(1).opacity(arrival == nil || isIn ? 1 : 0)
            if arrival != nil { picture(0).opacity(isIn ? 0 : 1) }
        }
        .animation(.easeInOut(duration: OrbWay.calmFade), value: isIn)
        .task(id: isHere) { isIn = isHere }
    }
}

/// One frame of it.
struct OrbPicture: View {
    @Environment(\.colorScheme) private var scheme
    let side: Double
    let step: OrbMemory.Step
    let time: Double
    let mirror: OrbMemory.Mirror
    /// What it hears and feels; nil for one that only shows the state.
    var life: OrbLife?
    var arrival: OrbArrival?
    /// How far it is from the app's icon.
    var way = 1.0

    /// What's left out at a size, and how much of its place it fills.
    private static func look(at side: Double) -> (small: Double, zoom: Double) {
        side < 32 ? (1, 1.2) : side < 96 ? (0.5, 1.08) : (0, 1)
    }

    /// It grows on its way, so what's left out comes gently.
    private var look: (small: Double, zoom: Double) {
        let there = Self.look(at: side)
        guard let arrival, way < 1 else { return there }
        let here = Self.look(at: arrival.from)
        return (here.small + (there.small - here.small) * way, here.zoom + (there.zoom - here.zoom) * way)
    }

    /// The shader always wants a picture.
    private static let nothing = OrbSubject.blank.map { Image(decorative: $0, scale: 1) } ?? Image(uiImage: UIImage())

    var body: some View {
        let levels = step.levels
        let look = look
        let spin = (life ?? .none).spin
        return Rectangle()
            .colorEffect(
                ShaderLibrary.orbLook(
                    .boundingRect, .float3(Double(step.from.rawValue), Double(step.to.rawValue), step.blend),
                    // The whole of all loops, as a float gets coarse after hours.
                    .float4(time.truncatingRemainder(dividingBy: 12), scheme == .light ? 1 : 0, look.small, look.zoom),
                    .float4(levels[0], levels[1], levels[2], levels[3]),
                    .float4(levels[4], levels[5], levels[6], levels[7]),
                    .colour(mirror.now?.top), .colour(mirror.now?.bottom),
                    .colour(mirror.before?.top), .colour(mirror.before?.bottom),
                    .float(mirror.melt), .float2(way, Double(arrival?.kind.rawValue ?? 0)),
                    .float(life == nil ? 0 : 1), .numbers(spin), .floatArray((life ?? .none).values), .image(mirror.pair ?? Self.nothing))
            )
            .frame(width: arrival == nil ? side : nil, height: arrival == nil ? side : nil)
            .aspectRatio(1, contentMode: .fit)
            .accessibilityHidden(true)
    }
}

extension Shader.Argument {
    fileprivate static func numbers(_ all: SIMD4<Float>) -> Self { .float4(all.x, all.y, all.z, all.w) }

    fileprivate static func colour(_ colour: SIMD4<Float>?) -> Self {
        let colour = colour ?? .zero
        return .float4(colour.x, colour.y, colour.z, colour.w)
    }
}
