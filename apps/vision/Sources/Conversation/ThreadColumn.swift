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
    /// Whether the marks of a list can stand in the margin, so that all words begin at
    /// one edge. Not further in, nor in something with edges of its own.
    var hangsMarks = false

    /// In the middle of `room`, as wide as it can be beside the sidebars.
    init(in room: Double, beside floating: FloatingRoom? = nil) {
        let isBeside = floating?.isBeside == true
        let side = isBeside ? (floating?.side ?? 0) + 14 : Self.margin
        width = max(0, min(Self.measure, room - 2 * side))
        lead = max(0, (room - width) / 2)
        trail = lead
        hangsMarks = true
    }

    /// Where the message box begins: with the words, or where they have little room
    /// closer to the edge, as in Messages. It's never wider than the words can be.
    var inset: Double {
        lead > Self.margin ? lead : max(12, (width + lead + trail - Self.measure) / 2)
    }

    init() {}

    /// What a message is set in. Long lines want more room between them.
    var font: Font { hangsMarks && width >= 600 ? .body.leading(.loose) : .body }
}

extension EnvironmentValues {
    @Entry var threadColumn = ThreadColumn()
    /// How much of a thread shows at once.
    @Entry var threadHeight = 1000.0
    /// Whether nobody is at the thread, and it only waits for them. What asks other servers
    /// or runs an agent's code waits as well.
    @Entry var threadWaits = false
}
