// Written from orb.json by tools/orb.swift.

/// What the orb says. The same on every surface.
enum OrbState: Int, CaseIterable, Sendable {
    case connecting, listening, working, speaking, muted, over

    var title: String {
        switch self {
        case .connecting: "Connecting"
        case .listening: "Listening"
        case .working: "Working"
        case .speaking: "Speaking"
        case .muted: "Muted"
        case .over: "Ended"
        }
    }

    /// How long a loop takes, in seconds; 0 if it doesn't move.
    var loop: Double {
        switch self {
        case .connecting: 2.4
        case .listening: 2.0
        case .working: 2.4
        case .speaking: 2.4
        case .muted: 0.0
        case .over: 0.0
        }
    }

    /// Where in its loop it says most, for a still.
    var still: Double {
        switch self {
        case .connecting: 0.04
        case .listening: 0.33
        case .working: 0.0
        case .speaking: 0.5
        case .muted: 0.0
        case .over: 0.0
        }
    }
}

/// How the app's icon becomes the orb, and the orb the icon again.
enum OrbWay: Int, Sendable {
    /// Its two circles meet.
    case meets
    /// Its eye opens.
    case opens

    /// In seconds.
    var there: Double { self == .meets ? 0.9 : 0.6 }
    var back: Double { self == .meets ? 0.6 : 0.5 }

    /// How long the rest of the first takes once the talk is there.
    static let givesWay = 0.12
    /// How long the fade takes in its place, with Reduce Motion.
    static let calmFade = 0.25
}

/// How it shows a voice, and how it gives way under a finger and spins; see `orb.json`.
enum OrbTimes {
    static let voiceSteps = 64
    static let voiceTravel = 0.9
    static let voiceDelay = 0.1
    /// How many steps a ring of a low voice and of a whistle has, and how high they are.
    static let lowRing = 21.0, lowHeight = 0.042
    static let highRing = 7.0, highHeight = 0.011

    static let touches = 4
    static let reach = 0.78
    static let depth = 0.17
    static let swing = 3.2, damping = 0.24
    static let wave = 0.045, waveSpeed = 4.2, waveFades = 0.5

    static let runsOn = 0.9
    static let mostSpin = 14.0
    static let home = 1.4
}
