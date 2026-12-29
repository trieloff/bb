import SwiftUI

/// What a thread is known by: its colour, a few pictures and when it worked, as the
/// Decisions plugin keeps it.
struct Cover: Codable, Equatable, Sendable {
    struct Picture: Codable, Hashable, Identifiable, Sendable {
        /// Of what's in it, so it never changes.
        let hash: String
        let width, height: Double
        /// "hand", "user", "shown", "agent", "readme" or "repo".
        let from: String
        var id: String { hash }
    }

    /// How often it was asked something, in steps of equal length.
    struct Turns: Codable, Equatable, Sendable {
        /// In milliseconds since 1970.
        let from: Double
        let step: Double
        let counts: [Double]
    }

    let threadId: String
    /// The thread's from its creation on. Only the person changes it.
    var hue: Int
    /// "hand", or where bb once had it from: "name", "pinned", "picture" or "project".
    var hueFrom: String
    /// The best first, six at most.
    var pictures: [Picture] = []
    /// How many the thread has in all; nil while that isn't known.
    var total: Int?
    var turns: Turns?

    /// Whether the person chose it rather than bb.
    var isByHand: Bool { hueFrom == "hand" || pictures.first?.from == "hand" }
}

extension Cover {
    /// For a thread bb has no cover of, or not yet: no pictures, and the colour its name has
    /// everywhere, as the plugin works it out for a new one. One that's alone needn't be told from
    /// others with that name.
    init(threadID: String, name: String, isAlone: Bool) {
        let hue = Self.hue(of: name)
        self.init(
            threadId: threadID, hue: isAlone ? hue : Self.hue(hue, within: threadID),
            hueFrom: "name")
    }

    /// That of the letters in a thread's row.
    static func hue(of name: String) -> Int {
        let part = ThreadTile.hue(of: name) * 6
        let rest = part - part.rounded(.down)
        let value = 0.7
        let low = value * 0.5
        let falling = value * (1 - 0.5 * rest)
        let rising = value * (1 - 0.5 * (1 - rest))
        let (red, green, blue): (Double, Double, Double) =
            switch Int(part) {
            case 0: (value, rising, low)
            case 1: (falling, value, low)
            case 2: (low, value, rising)
            case 3: (low, falling, value)
            case 4: (rising, low, value)
            default: (value, low, falling)
            }
        return Oklab.hue(red: red, green: green, blue: blue)
    }

    /// Threads of one project are near each other, but not the same.
    static func hue(_ hue: Int, within threadID: String) -> Int {
        (hue + (Int(threadID.steadyHash % 5) - 2) * 15 + 360) % 360
    }
}
