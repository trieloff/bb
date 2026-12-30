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
        case .working: 0.12
        case .speaking: 0.5
        case .muted: 0.0
        case .over: 0.0
        }
    }
}
