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
    /// Of whoever is heard, from 0 to 1. Read in each frame, so that nothing else is laid out again.
    let level: @MainActor () -> Double

    @State private var memory = OrbMemory()
    @State private var began = Date.now
    /// The state it came to rest in. It isn't drawn again until there's another.
    @State private var rested: OrbState?

    var body: some View {
        if isStill {
            OrbPicture(
                state: state, side: side, step: .init(from: state, levels: .init(repeating: 0.5, count: 8)),
                time: state.loop * state.still, mirror: memory.mirror(subject, at: 0, isCalm: true))
        } else {
            let isAtRest = rested == state
            let isAway = phase == .background
            TimelineView(.animation(minimumInterval: 1 / 30, paused: isAtRest || isAway)) { now in
                let time = now.date.timeIntervalSince(began)
                OrbPicture(
                    state: state, side: side,
                    step: isAtRest
                        ? .init(from: state) : memory.step(to: state, level: isAway ? 0 : level(), at: time),
                    time: time, mirror: memory.mirror(subject, at: time))
            }
            .task(id: state) {
                rested = nil
                guard !state.moves else { return }
                try? await Task.sleep(for: .seconds(0.6))
                if !Task.isCancelled { rested = state }
            }
        }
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

    private var small: Double { side < 32 ? 1 : side < 96 ? 0.5 : 0 }
    private var zoom: Double { side < 32 ? 1.2 : side < 96 ? 1.08 : 1 }

    /// The shader always wants a picture.
    private static let nothing = OrbSubject.blank.map { Image(decorative: $0, scale: 1) } ?? Image(uiImage: UIImage())

    var body: some View {
        let levels = step.levels
        return Rectangle()
            .colorEffect(
                ShaderLibrary.orbLook(
                    .boundingRect, .float3(Double(step.from.rawValue), Double(state.rawValue), step.blend),
                    // The whole of all loops, as a float gets coarse after hours.
                    .float4(time.truncatingRemainder(dividingBy: 12), scheme == .light ? 1 : 0, small, zoom),
                    .float4(levels[0], levels[1], levels[2], levels[3]),
                    .float4(levels[4], levels[5], levels[6], levels[7]),
                    .colour(mirror.now?.top), .colour(mirror.now?.bottom),
                    .colour(mirror.before?.top), .colour(mirror.before?.bottom),
                    .float(mirror.melt), .image(mirror.pair ?? Self.nothing))
            )
            .frame(width: side, height: side)
            .accessibilityHidden(true)
    }
}

extension Shader.Argument {
    fileprivate static func colour(_ colour: SIMD4<Float>?) -> Self {
        let colour = colour ?? .zero
        return .float4(colour.x, colour.y, colour.z, colour.w)
    }
}
