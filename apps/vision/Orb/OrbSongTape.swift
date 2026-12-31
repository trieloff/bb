import Synchronization

/// Plays an `OrbSong` into whatever asks for the next samples: the hum, the tone and all that fades
/// between them, without a click wherever it's cut.
final class OrbSongTape: Sendable {
    private struct Tape {
        var hum: [Float] = []
        var tone: [Float] = []
        /// The next sample of the hum.
        var at = 0
        /// How loud the hum is, what it's on its way to, and how much of that in a sample.
        var gain: Float = 0
        var goal: Float = 0
        var step: Float = 0
        /// The next sample of the tone, while it's heard, how loud it is, and how fast that goes.
        var toneAt: Int?
        var toneGain: Float = 1
        var toneStep: Float = 0

        mutating func fade(to goal: Float, in seconds: Double) {
            self.goal = goal
            step = Float(1 / (seconds * OrbSong.rate))
        }

        mutating func next() -> Float {
            guard !hum.isEmpty, !tone.isEmpty else { return 0 }
            var sample: Float = 0
            gain = gain < goal ? min(goal, gain + step) : max(goal, gain - step)
            if gain > 0 {
                sample = hum[at] * gain
                at = (at + 1) % hum.count
            }
            if let place = toneAt {
                sample += tone[place] * toneGain
                toneGain = max(0, toneGain - toneStep)
                toneAt = place + 1 < tone.count && toneGain > 0 ? place + 1 : nil
            }
            return sample
        }
    }

    private let tape = Mutex(Tape())

    /// What it plays. Until that's there it's silent, and begins then with whatever it was told.
    func load(hum: [Float], tone: [Float]) {
        tape.withLock { ($0.hum, $0.tone) = (hum, tone) }
    }

    func hum() {
        tape.withLock { $0.fade(to: 1, in: OrbSong.comes) }
    }

    func ring() {
        tape.withLock { tape in
            tape.fade(to: 0, in: OrbSong.givesWay)
            (tape.toneAt, tape.toneGain, tape.toneStep) = (0, 1, 0)
        }
    }

    func rest() {
        tape.withLock { tape in
            tape.fade(to: 0, in: OrbSong.goes)
            tape.toneStep = tape.step
        }
    }

    /// After a break, whatever goes on comes again from silence.
    func resume() {
        tape.withLock { ($0.gain, $0.toneAt) = (0, nil) }
    }

    var isSounding: Bool { tape.withLock { $0.gain > 0 || $0.toneAt != nil } }

    /// Called where sound is played, which can't wait for anything.
    func play(into out: UnsafeMutableBufferPointer<Float>) {
        tape.withLock { tape in for index in out.indices { out[index] = tape.next() } }
    }
}
