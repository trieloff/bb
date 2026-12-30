import SwiftUI

/// Keeps the last levels, so that the wave can travel, and what the orb comes from.
@MainActor
final class OrbMemory {
    struct Step {
        /// The state it comes from, and how far it is from there, from 0 to 1.
        var from: OrbState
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
    private var changed = 0.0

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
    private var moved = 0.0
    private var held = OrbState.connecting

    /// How far it is from the app's icon, from 0 to 1. It turns round wherever it is.
    func way(_ arrival: OrbArrival?, _ state: OrbState, at time: Double) -> Double {
        guard let arrival else { return 1 }
        let isTalking = state != .connecting && state != .over
        let past = max(0, time - moved)
        moved = time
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
        guard let arrival else { return state }
        if arrival.isHere, state != .over { held = state }
        return arrival.isHere && state != .over ? state : held
    }

    func step(to state: OrbState, level: Double, at time: Double) -> Step {
        // The first one comes from nowhere.
        if state != to { (from, to, changed) = (to ?? state, state, time) }
        let past = min(0.1, max(0, time - last))
        last = time
        // Up fast, down slowly.
        shown += (level - shown) * (1 - exp(-past / (level > shown ? 0.06 : 0.22)))
        if time - kept >= 0.045 {
            kept = time
            levels = [Float(shown)] + levels.dropLast()
        }
        levels[0] = Float(shown)
        let x = min(1, max(0, (time - changed) / 0.45))
        if x == 1 { from = to }
        let from = from ?? state
        return Step(from: from, blend: from == state ? 0 : x * x * (3 - 2 * x), levels: levels)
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
    /// Of whoever is heard, from 0 to 1. Read in each frame, so that nothing else is laid out again.
    let level: @MainActor () -> Double

    @State private var memory = OrbMemory()
    @State private var began = Date.now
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
            TimelineView(.animation(minimumInterval: 1 / 30, paused: isAtRest || isAway)) { now in
                let time = now.date.timeIntervalSince(began)
                let shown = memory.shown(state, arrival)
                OrbPicture(
                    state: shown, side: side,
                    step: isAtRest
                        ? .init(from: shown) : memory.step(to: shown, level: isAway ? 0 : level(), at: time),
                    time: time, mirror: memory.mirror(subject, at: time), arrival: arrival,
                    way: isAtRest ? (isHere ? 1 : 0) : memory.way(arrival, state, at: time))
            }
            .task(id: goal) {
                rested = nil
                guard !state.moves || !isHere else { return }
                try? await Task.sleep(for: .seconds(max(0.6, (arrival?.kind.there ?? 0) + 0.1)))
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
                state: shown, side: side, step: .init(from: shown, levels: .init(repeating: 0.5, count: 8)),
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
    let state: OrbState
    let side: Double
    let step: OrbMemory.Step
    let time: Double
    let mirror: OrbMemory.Mirror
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
        return Rectangle()
            .colorEffect(
                ShaderLibrary.orbLook(
                    .boundingRect, .float3(Double(step.from.rawValue), Double(state.rawValue), step.blend),
                    // The whole of all loops, as a float gets coarse after hours.
                    .float4(time.truncatingRemainder(dividingBy: 12), scheme == .light ? 1 : 0, look.small, look.zoom),
                    .float4(levels[0], levels[1], levels[2], levels[3]),
                    .float4(levels[4], levels[5], levels[6], levels[7]),
                    .colour(mirror.now?.top), .colour(mirror.now?.bottom),
                    .colour(mirror.before?.top), .colour(mirror.before?.bottom),
                    .float(mirror.melt), .float2(way, Double(arrival?.kind.rawValue ?? 0)), .image(mirror.pair ?? Self.nothing))
            )
            .frame(width: arrival == nil ? side : nil, height: arrival == nil ? side : nil)
            .aspectRatio(1, contentMode: .fit)
            .accessibilityHidden(true)
    }
}

extension Shader.Argument {
    fileprivate static func colour(_ colour: SIMD4<Float>?) -> Self {
        let colour = colour ?? .zero
        return .float4(colour.x, colour.y, colour.z, colour.w)
    }
}
