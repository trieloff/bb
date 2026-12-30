import SwiftUI

extension InboxFocus {
    /// How the one in front came there.
    struct Arrival: Equatable {
        /// From where it is in the pile, seen from the one before; nil for the page that says
        /// nothing waits.
        enum Side { case before, after }
        let side: Side?
        let time = ContinuousClock.now

        /// Going back to the Inbox makes its views anew, and then nothing arrives.
        var isFresh: Bool { time.duration(to: .now) < .seconds(0.5) }
    }
}

/// Has the next card come in from its side of the pile, for as short a time as one looks up.
struct Arrives: ViewModifier {
    @Environment(\.layoutDirection) private var direction
    /// Nil for something that's there at once.
    private let arrival: InboxFocus.Arrival?

    private static let way = 56.0

    init(_ arrival: InboxFocus.Arrival?) { self.arrival = arrival }

    func body(content: Content) -> some View {
        content.modifier(ComesIn(from: CGSize(width: start, height: 0), isNew: arrival?.isFresh == true))
    }

    private var start: Double {
        let way = direction == .rightToLeft ? -Self.way : Self.way
        return switch arrival?.side {
        case .after: way
        case .before: -way
        case nil: 0
        }
    }
}
