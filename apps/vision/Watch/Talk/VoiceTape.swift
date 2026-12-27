import Synchronization

/// What bb says on its way to the speaker, each piece at its own place in time. Where the
/// next one isn't there in time it fades out, rather than breaking off with a crack.
final class VoiceTape: Sendable {
    private struct Piece {
        let start: Int
        var samples: [Float]
        var end: Int { start + samples.count }
    }

    private struct Tape {
        var pieces: [Piece] = []
        /// The next sample to be played.
        var at = 0
        var gain: Float = 0

        mutating func play(into out: UnsafeMutableBufferPointer<Float>) {
            let step = 1 / Float(VoiceTape.fade)
            var index = pieces.firstIndex { $0.end > at } ?? pieces.count
            var end = end(from: index)
            for place in out.indices {
                if index < pieces.count, pieces[index].end <= at {
                    index += 1
                    if at >= end { end = self.end(from: index) }
                }
                if index < pieces.count, pieces[index].start <= at {
                    gain = min(1, gain + step, Float(end - at) * step)
                    out[place] = pieces[index].samples[at - pieces[index].start] * gain
                } else {
                    gain = 0
                    out[place] = 0
                }
                at += 1
            }
        }

        /// Where the pieces stop that follow each other from here on.
        private func end(from index: Int) -> Int {
            guard index < pieces.count else { return 0 }
            var last = index
            while last + 1 < pieces.count, pieces[last + 1].start <= pieces[last].end { last += 1 }
            return pieces[last].end
        }
    }

    /// 8 ms, too short to be heard as such.
    static let fade = Int(LineFormat.rate * 0.008)
    private let tape = Mutex(Tape())

    /// Seconds played since the beginning, silence included.
    var now: Double { Double(tape.withLock { $0.at }) / LineFormat.rate }

    func add(_ samples: [Float], at seconds: Double) {
        let start = Int((seconds * LineFormat.rate).rounded())
        tape.withLock { tape in
            // Not where it's played: letting go of them takes time.
            tape.pieces.removeAll { $0.end <= tape.at }
            tape.pieces.append(Piece(start: start, samples: samples))
        }
    }

    /// Ends as soon as it can without a crack.
    func cut() {
        tape.withLock { tape in
            let end = tape.at + Self.fade
            tape.pieces.removeAll { $0.start >= end }
            guard let last = tape.pieces.indices.last, tape.pieces[last].end > end else { return }
            tape.pieces[last].samples.removeLast(tape.pieces[last].end - end)
        }
    }

    /// Called where sound is played, which can't wait for anything.
    func play(into out: UnsafeMutableBufferPointer<Float>) {
        tape.withLock { $0.play(into: out) }
    }
}
