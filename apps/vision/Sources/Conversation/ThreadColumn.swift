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

    /// In the middle of `room`, and as wide as it can be.
    init(in room: Double, keepingFree side: Double = margin) {
        width = max(0, min(Self.measure, room - 2 * side))
        lead = max(0, (room - width) / 2)
        trail = lead
    }

    init() {}
}

extension EnvironmentValues {
    @Entry var threadColumn = ThreadColumn()
}
