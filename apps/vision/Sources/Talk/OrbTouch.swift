import AVFAudio
import SwiftUI

extension View {
    /// Has the talk's orb give way under a finger or the pointer, and spin with it. Whatever begins
    /// on the orb is the orb's; beside it, the view scrolls as ever.
    @ViewBuilder
    func playsWithOrb(of talk: PageTalk, side: Double) -> some View {
        #if os(visionOS)
            // There it's in the room.
            self
        #else
            modifier(PlaysWithOrb(talk: talk, side: side))
        #endif
    }
}

/// The part of the orb's square that's the orb.
struct OrbReach: Shape {
    nonisolated func path(in rect: CGRect) -> Path {
        let side = min(rect.width, rect.height) * OrbTimes.reach
        return Path(ellipseIn: CGRect(x: rect.midX - side / 2, y: rect.midY - side / 2, width: side, height: side))
    }

    /// Where a point in its square is on the picture: from -1 to 1, with y up.
    static func place(_ point: CGPoint, side: Double) -> SIMD2<Double> {
        SIMD2(point.x / side * 2 - 1, 1 - point.y / side * 2)
    }
}

extension AVAudioSession {
    /// The app's own session for the sound of a touch, beside the page's, which has the talk. It's one
    /// that mixes and keeps still with the phone on silent, so it never interrupts nor lowers what's
    /// heard. False if something else in the app listens or plays, which keeps it as it has it.
    func allowsTouch() -> Bool {
        guard [.ambient, .soloAmbient].contains(category) else { return false }
        if category != .ambient { try? setCategory(.ambient) }
        return true
    }
}

#if !os(visionOS)
    private struct PlaysWithOrb: ViewModifier {
        @Environment(\.accessibilityReduceMotion) private var isStill
        let talk: PageTalk
        let side: Double
        /// Without motion, a touch only changes its light.
        @State private var isLit = false
        @State private var feel = OrbFeel()

        private var canPlay: Bool { talk.call?.isLive == true && talk.flight.trip == nil }

        func body(content: Content) -> some View {
            content
                .brightness(isLit ? 0.16 : 0)
                .animation(.easeOut(duration: isLit ? 0.05 : 0.4), value: isLit)
                .contentShape(OrbReach())
                .gesture(OrbTouch(isOn: canPlay, act: act))
        }

        private func act(_ touch: OrbTouch.Moment) {
            let play = talk.orb.play
            let place = OrbReach.place(touch.point, side: side)
            let time = Date.now.timeIntervalSince(talk.orb.began)
            switch touch.phase {
            case .began:
                // What bb says goes on, and the touch is softer still meanwhile.
                feel.touched(touch.strength, isSpeaking: talk.call?.state == .speaking)
                if isStill { isLit = true } else { play.touch(at: place, strength: touch.strength, time: time) }
            case .moved:
                if !isStill { play.drag(to: place, time: time) }
            case .ended:
                isLit = false
                play.release(at: time)
            }
        }
    }

    /// Takes a finger from the moment it's there. What scrolls or goes away with a drag has to wait
    /// for this one to fail, which it never does.
    struct OrbTouch: UIGestureRecognizerRepresentable {
        struct Moment {
            enum Phase { case began, moved, ended }
            let phase: Phase
            let point: CGPoint
            /// How hard it's touched, from 0 to 1.
            let strength: Double
        }
        let isOn: Bool
        let act: (Moment) -> Void

        func makeCoordinator(converter: CoordinateSpaceConverter) -> First { First() }

        func makeUIGestureRecognizer(context: Context) -> Finger {
            let finger = Finger()
            finger.delegate = context.coordinator
            return finger
        }

        func updateUIGestureRecognizer(_ finger: Finger, context: Context) { finger.isEnabled = isOn }

        func handleUIGestureRecognizerAction(_ finger: Finger, context: Context) {
            let phase: Moment.Phase
            switch finger.state {
            case .began: phase = .began
            case .changed: phase = .moved
            case .ended, .cancelled: phase = .ended
            default: return
            }
            act(Moment(phase: phase, point: context.converter.localLocation, strength: finger.strength))
        }

        final class First: NSObject, UIGestureRecognizerDelegate {
            func gestureRecognizer(
                _ recognizer: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer
            ) -> Bool { other is UIPanGestureRecognizer }
        }

        final class Finger: UIGestureRecognizer {
            private(set) var strength = 0.5
            private weak var touch: UITouch?

            /// A finger that presses is broader. A pointer always is the same.
            static func strength(of radius: Double) -> Double {
                radius <= 1 ? 0.5 : min(1, max(0, (radius - 14) / 26))
            }

            override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
                guard touch == nil, let first = touches.first else {
                    touches.forEach { ignore($0, for: event) }
                    return
                }
                touch = first
                strength = first.type == .direct ? Self.strength(of: first.majorRadius) : 0.5
                state = .began
            }

            override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
                if let touch, touches.contains(touch) { state = .changed }
            }

            override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
                if let touch, touches.contains(touch) { state = .ended }
            }

            override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { state = .cancelled }

            override func reset() {
                super.reset()
                touch = nil
            }
        }
    }

    /// What a touch on the orb feels and sounds like.
    @MainActor
    final class OrbFeel {
        private let tick = UIImpactFeedbackGenerator(style: .soft)
        private var player: AVAudioPlayer?

        func touched(_ strength: Double, isSpeaking: Bool) {
            tick.impactOccurred(intensity: 0.45 + 0.45 * strength)
            tick.prepare()
            // Nobody should hear a test on a Mac.
            #if !targetEnvironment(simulator)
                sound(strength, isSpeaking: isSpeaking)
            #endif
        }

        private func sound(_ strength: Double, isSpeaking: Bool) {
<<<<<<< origin/merge/after
            guard AVAudioSession.sharedInstance().allowsTouch() else { return }
            let samples = OrbSound.drop.samples(
||||||| feat/orb-alive
            let audio = AVAudioSession.sharedInstance()
            // Something else in the app listens or plays, and keeps it as it has it.
            guard [.ambient, .soloAmbient].contains(audio.category) else { return }
            if audio.category != .ambient { try? audio.setCategory(.ambient) }
            let samples = OrbSound.drop.samples(
=======
            let audio = AVAudioSession.sharedInstance()
            // Something else in the app listens or plays, and keeps it as it has it.
            guard [.ambient, .soloAmbient].contains(audio.category) else { return }
            if audio.category != .ambient { try? audio.setCategory(.ambient) }
            let samples = OrbSound.samples(
>>>>>>> local
                strength: strength, chance: (.random(in: 0...1), .random(in: 0...1)))
            player = try? AVAudioPlayer(data: OrbSound.wave(samples))
            player?.volume = isSpeaking ? 0.5 : 1
            player?.play()
        }
    }
#endif
