import SwiftUI

/// Takes one of a row away: it fades, and then the others close the gap. Until they stand still, no
/// other goes, as a second tap would hit one that only just got there.
@MainActor
struct Leaving {
    private var end: ContinuousClock.Instant?

    /// For each of the row. What comes in is there at once.
    static let fade = AnyTransition.asymmetric(insertion: .identity, removal: .opacity.animation(.quick))

    mutating func leave(at now: ContinuousClock.Instant = .now, _ remove: () -> Void) {
        guard end.map({ $0 <= now }) ?? true else { return }
        end = now + .seconds(Tempo.quick + Tempo.place)
        withAnimation(.unlessStill(.place.delay(Tempo.quick))) { remove() }
    }
}
