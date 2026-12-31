import Foundation

/// The sound of a finger on the orb, worked out anew for each touch: water and metal, never twice
/// the same. It's short and so quiet that the talk's microphone hardly hears it.
enum OrbSound: String, CaseIterable, Sendable {
    /// A drop falls into water.
    case drop
    /// A small bowl of metal, struck under water.
    case bowl
    /// Two bubbles, close after each other.
    case bubbles

    static let rate = 44_100.0
    static let seconds = 0.18
    /// The loudest it gets, of 1.
    static let peak = 0.09

    /// - Parameters:
    ///   - strength: from 0, hardly touched, to 1. A light touch is higher, and softer.
    ///   - chance: two numbers from 0 to 1, for what's different each time.
    func samples(strength: Double, chance: (Double, Double)) -> [Double] {
        let strength = min(1, max(0, strength))
        let high = pow(2, (0.5 - strength) * 0.7 + (chance.0 - 0.5) * 0.22)
        let count = Int(Self.seconds * Self.rate)
        var voices: [Voice]
        switch self {
        case .drop:
            // As a bubble closes its tone goes up.
            voices = [
                Voice(tone: 760 * high, rise: 7 + 3 * chance.1, fades: 0.030, size: 1),
                Voice(tone: 2_350 * high, rise: 0, fades: 0.018, size: 0.16),
                Voice(tone: 210 * high, rise: -2, fades: 0.022, size: 0.5),
            ]
        case .bowl:
            // Its tones aren't whole multiples of each other, which is what makes it metal.
            voices = [(1, 1, 0.050), (2.76, 0.42, 0.032), (5.40, 0.15, 0.018)].map {
                Voice(tone: 640 * high * $0.0, rise: -0.5, fades: $0.2, size: $0.1, sway: 0.012 + 0.012 * chance.1)
            }
            voices.append(Voice(tone: 240 * high, rise: 4, fades: 0.02, size: 0.4))
        case .bubbles:
            let gap = 0.045 + 0.018 * chance.1
            voices = [
                Voice(tone: 540 * high, rise: 9, fades: 0.020, size: 1),
                Voice(tone: 880 * high, rise: 10, fades: 0.018, size: 0.7, starts: gap),
                Voice(tone: 3_100 * high, rise: 0, fades: 0.014, size: 0.10),
            ]
        }
        var sound = (0..<count).map { index in
            let time = Double(index) / Self.rate
            return voices.reduce(0) { $0 + $1.at(time) }
        }
        let most = sound.map(abs).max() ?? 1
        let loud = Self.peak * (0.55 + 0.45 * strength) / max(most, 0.001)
        for index in sound.indices {
            // Silent at both ends, or it would click.
            let end = min(1, Double(count - 1 - index) / (0.03 * Self.rate))
            sound[index] *= loud * end * end
        }
        return sound
    }

    /// One tone that dies away.
    private struct Voice {
        let tone: Double
        /// How much it goes up in a second, of itself.
        let rise: Double
        let fades: Double
        let size: Double
        var sway = 0.0
        var starts = 0.0

        func at(_ time: Double) -> Double {
            let time = time - starts
            guard time > 0 else { return 0 }
            let turns = tone * (time + rise * time * time / 2) + tone * sway * sin(2 * .pi * 24 * time) / (2 * .pi * 24)
            return size * min(1, time / 0.0015) * exp(-time / fades) * sin(2 * .pi * turns)
        }
    }

    /// As a file that any player takes.
    static func wave(_ samples: [Double]) -> Data {
        var data = Data()
        func add(_ text: String) { data.append(contentsOf: text.utf8) }
        func add(_ number: some FixedWidthInteger) { withUnsafeBytes(of: number.littleEndian) { data.append(contentsOf: $0) } }
        add("RIFF"); add(UInt32(36 + samples.count * 2)); add("WAVEfmt "); add(UInt32(16))
        add(UInt16(1)); add(UInt16(1)); add(UInt32(rate)); add(UInt32(rate) * 2); add(UInt16(2)); add(UInt16(16))
        add("data"); add(UInt32(samples.count * 2))
        for sample in samples { add(Int16(max(-1, min(1, sample)) * 32_767)) }
        return data
    }
}
