import SwiftUI

/// What the talk does, as a drop of liquid metal whose skin is the voice. It has the colour of the
/// thread the talk is about.
struct TalkOrb: View {
    @Environment(OpenLine.self) private var line
    @Environment(WristDesk.self) private var desk
    @Environment(\.accessibilityReduceMotion) private var isStill
    @WristDown private var isDim
    @State private var reel = OrbReel()
    /// The state it has fully become.
    @State private var settled: OrbState?
    let isBehindWords: Bool

    var body: some View {
        let state = OrbState(line)
        let tint = desk.hue(about: line.subject).map { OrbTint(hue: $0) } ?? .icon
        let isHeld = isStill || isDim
        // What doesn't move still has to become so.
        let isResting = isHeld || (!state.moves && settled == state)
        TimelineView(.animation(minimumInterval: 1 / (2 * OrbState.rate), paused: isResting)) { time in
            let layers = reel.layers(
                of: state, at: isResting ? nil : time.date.timeIntervalSinceReferenceDate,
                // Speech lies low between silence and as loud as can be.
                level: min(1, line.level.squareRoot() * 1.3), tint: tint)
            ZStack {
                // Added up, a fade lets nothing through.
                ForEach(layers.indices, id: \.self) { place in
                    Image(decorative: layers[place].picture, scale: 2).resizable()
                        .tinted(layers[place].tint)
                        .opacity(layers[place].share * light)
                        .blendMode(.plusLighter)
                }
            }
        }
        .aspectRatio(1, contentMode: .fit)
        // Only its glow reaches the edge.
        .padding(.vertical, -8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: state) {
            try? await Task.sleep(for: .seconds(OrbReel.change))
            if !Task.isCancelled { settled = state }
        }
        .task(id: line.subject?.threadID) { await desk.learnHue(about: line.subject) }
        .accessibilityElement()
        .accessibilityLabel(state.title)
        .accessibilityIdentifier("talk-orb")
    }

    /// Words over it have to be read.
    private var light: Double { isDim ? 0.45 : isBehindWords ? 0.35 : 1 }
}
