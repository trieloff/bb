import Foundation

/// What a talk sounds like before one can speak: a finger goes round the rim of the bowl that a
/// touch strikes (`OrbSound`), for as long as it connects, and one small tone of it says that bb
/// listens. All of it is numbers, so another sound is other numbers.
struct OrbSong: Sendable {
    /// A part of the bowl that sounds under the finger. It swells and fades with the orb.
    struct Rub: Sendable {
        var tone: Double
        var size: Double
        /// How much of it the breath takes away, from 0 to 1.
        var depth: Double
        /// How far behind the orb's it breathes, of one breath.
        var late = 0.0
        /// How many tones it really is, next to each other over so many Hz. Two beat slowly against
        /// each other, as in any bowl that isn't quite round. Many are water.
        var lines = 2
        var spread = 0.25
    }

    /// A strike that goes up to its tone and dies away.
    struct Strike: Sendable {
        var at = 0.0
        var from: Double
        var to: Double
        /// How long the way up takes, and the end; both in seconds, until a third is left.
        var climbs = 0.03
        var fades: Double
        var size: Double
        /// What makes it metal: the bowl's other two tones.
        var metal = 1.0
    }

    var rubs: [Rub]
    var strikes: [Strike]

    static let rate = 24_000.0
    /// Five of the orb's breaths. Each is a little different, and then it begins again.
    static let breaths = 5
    static let loop = OrbState.connecting.loop * Double(breaths)
    static let toneLength = 0.38
    /// How loud either is at its loudest, as the mean of a fiftieth of a second. bb's voice is some 0.1.
    /// Nobody is sent the first. The tone is no louder than a touch, and of what's sent, 0.02 would
    /// count as speech: the microphone needs to take away only a third of the echo.
    static let humLoudness = 0.0185
    static let toneLoudness = 0.03
    /// How much louder it is where little of the hum's lowest tone gets through, as from a phone, or
    /// where it's never quiet, as in a car.
    static let onLoudspeaker = 1.8

    /// How long the first takes to come, to give way to the tone, and to go without one.
    static let comes = 1.2
    static let givesWay = 0.25
    static let goes = 0.18

    /// The one in the app: an octave below the bowl that a touch strikes, up to that bowl's own tone.
    static let own = OrbSong(
        rubs: [
            Rub(tone: 320, size: 1, depth: 0.5),
            // Loudspeakers of phones and cars give little of that one, and the ear makes it up from these.
            Rub(tone: 640, size: 0.3, depth: 0.6, late: 0.04, spread: 0.17),
            Rub(tone: 320 * 2.76, size: 0.24, depth: 0.7, late: 0.08, spread: 0.42),
        ],
        strikes: [Strike(from: 480, to: 640, fades: 0.17, size: 1)])

    /// Goes on from its end to its beginning without a seam: each tone turns a whole number of times.
    func hum() -> [Float] {
        let count = Int(Self.loop * Self.rate)
        var sound = [Double](repeating: 0, count: count)
        for (place, rub) in rubs.enumerated() {
            let breath = (0..<count).map { index in
                let turns = Double(index) / Double(count) * Double(Self.breaths) - rub.late
                // The drops of the orb are together in the middle of a breath.
                return 1 - rub.depth * (0.5 + 0.5 * cos(2 * .pi * turns))
            }
            for line in 0..<rub.lines {
                // Many aren't evenly apart, or they'd beat together like a motor.
                let uneven = rub.lines > 2 ? Self.chance(place * 64 + line + 1000) - 0.5 : 0
                let aside = rub.lines < 2 ? 0 : (Double(line) + uneven) / Double(rub.lines - 1) - 0.5
                let turns = ((rub.tone + aside * rub.spread) * Self.loop).rounded()
                // Of two, one is weaker, or they would be silent together at times.
                let size = rub.size * (rub.lines == 2 ? [0.8, 0.2][line] : (1 - 1.6 * abs(aside)) / Double(rub.lines).squareRoot())
                let start = Self.chance(place * 64 + line)
                for index in 0..<count {
                    // As few whole turns as there are, to stay exact.
                    let turn = (turns * Double(index)).truncatingRemainder(dividingBy: Double(count)) / Double(count)
                    sound[index] += size * breath[index] * sin(2 * .pi * (turn + start))
                }
            }
        }
        return Self.level(sound, to: Self.humLoudness)
    }

    /// Silent at both ends.
    func tone() -> [Float] {
        let count = Int(Self.toneLength * Self.rate)
        var sound = [Double](repeating: 0, count: count)
        for strike in strikes {
            for (ratio, size, lasts) in [(1, 1, 1), (2.76, 0.16 * strike.metal, 0.5), (5.40, 0.04 * strike.metal, 0.3)] {
                for index in 0..<count {
                    let time = Double(index) / Self.rate - strike.at
                    guard time > 0 else { continue }
                    let turns = strike.to * time - (strike.to - strike.from) * strike.climbs * (1 - exp(-time / strike.climbs))
                    // As soft as a felt mallet.
                    let start = min(1, time / 0.012)
                    sound[index] += strike.size * size * start * start * (3 - 2 * start)
                        * exp(-time / (strike.fades * lasts)) * sin(2 * .pi * ratio * turns)
                }
            }
        }
        for index in sound.indices {
            let end = min(1, Double(count - 1 - index) / (0.16 * Self.rate))
            sound[index] *= end * end * (3 - 2 * end)
        }
        return Self.level(sound, to: Self.toneLoudness)
    }

    private static func level(_ sound: [Double], to loudness: Double) -> [Float] {
        let gain = loudness / max(Self.loudness(sound), 1e-9)
        return sound.map { Float($0 * gain) }
    }

    /// The most of any fiftieth of a second.
    static func loudness(_ sound: [Double]) -> Double {
        let step = Int(rate / 50)
        return stride(from: 0, to: sound.count, by: step).map { start in
            let part = sound[start..<min(sound.count, start + step)]
            return (part.reduce(0) { $0 + $1 * $1 } / Double(part.count)).squareRoot()
        }.max() ?? 0
    }

    /// The same each time, from 0 to 1.
    private static func chance(_ index: Int) -> Double {
        let value = sin(Double(index) * 12.9898 + 4.1) * 43_758.5453
        return value - value.rounded(.down)
    }
}
