import SwiftUI

/// The column a thread's words are in, and the room beside it up to the edges of the
/// window. What scrolls sideways takes all three.
struct ThreadColumn: Equatable, Sendable {
    /// Longer lines are hard to follow.
    static let measure = 760.0
    /// What's free beside it at least.
    static let margin = 20.0

    var width = measure
    var lead = margin
    var trail = margin

    /// In the middle of `room`, as wide as it can be beside the sidebars.
    init(in room: Double, beside floating: FloatingRoom? = nil) {
        let isBeside = floating?.isBeside == true
        let side = isBeside ? (floating?.side ?? 0) + 14 : Self.margin
        width = max(0, min(Self.measure, room - 2 * side))
        lead = max(0, (room - width) / 2)
        trail = lead
    }

    /// Where the message box begins: with the words, or where they have little room
    /// closer to the edge, as in Messages. It's never wider than the words can be.
    var inset: Double {
        lead > Self.margin ? lead : max(12, (width + lead + trail - Self.measure) / 2)
    }

    init() {}
}

extension EnvironmentValues {
    @Entry var threadColumn = ThreadColumn()
}
