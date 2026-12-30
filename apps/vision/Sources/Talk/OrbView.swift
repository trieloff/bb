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
    @Environment(\.colorScheme) private var scheme
    @Environment(\.scenePhase) private var phase
    let state: OrbState
    /// In points; says what is left out.
    let side: Double
    /// Of whoever is heard, from 0 to 1. Read in each frame, so that nothing else is laid out again.
    let level: @MainActor () -> Double

    @State private var memory = OrbMemory()
    @State private var began = Date.now
    /// The state it came to rest in. It isn't drawn again until there's another.
    @State private var rested: OrbState?

    private var small: Double { side < 32 ? 1 : side < 96 ? 0.5 : 0 }
    private var zoom: Double { side < 32 ? 1.2 : side < 96 ? 1.08 : 1 }

    var body: some View {
        if isStill {
            picture(.init(from: state, levels: .init(repeating: 0.5, count: 8)), at: state.loop * state.still)
        } else {
            let isAtRest = rested == state
            let isAway = phase == .background
            TimelineView(.animation(minimumInterval: 1 / 30, paused: isAtRest || isAway)) { now in
                let time = now.date.timeIntervalSince(began)
                picture(
                    isAtRest
                        ? .init(from: state) : memory.step(to: state, level: isAway ? 0 : level(), at: time),
                    at: time)
            }
            .task(id: state) {
                rested = nil
                guard !state.moves else { return }
                try? await Task.sleep(for: .seconds(0.6))
                if !Task.isCancelled { rested = state }
            }
        }
    }

    private func picture(_ step: OrbMemory.Step, at time: Double) -> some View {
        let levels = step.levels
        return Rectangle()
            .colorEffect(
                ShaderLibrary.orbLook(
                    .boundingRect, .float3(Double(step.from.rawValue), Double(state.rawValue), step.blend),
                    // The whole of all loops, as a float gets coarse after hours.
                    .float4(time.truncatingRemainder(dividingBy: 12), scheme == .light ? 1 : 0, small, zoom),
                    .float4(levels[0], levels[1], levels[2], levels[3]),
                    .float4(levels[4], levels[5], levels[6], levels[7]))
            )
            .frame(width: side, height: side)
            .accessibilityHidden(true)
    }
}
