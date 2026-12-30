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

/// Has the next card come in from its side of the pile, for as short a time as one looks up. The
/// one before is gone by then, and all of the new one is in its place for a finger from the
/// start: only how it's drawn moves. So nothing depends on this coming to its end.
struct Arrives: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.layoutDirection) private var direction
    private let side: InboxFocus.Arrival.Side?
    @State private var isThere: Bool

    private static let way = 56.0
    /// From nothing, the page would be empty for a few frames after the one before is gone.
    private static let faint = 0.5

    /// - Parameter arrival: nil for something that's there at once.
    init(_ arrival: InboxFocus.Arrival?) {
        side = arrival?.side
        _isThere = State(initialValue: arrival?.isFresh != true)
    }

    func body(content: Content) -> some View {
        content
            .offset(x: isThere || reducesMotion ? 0 : start)
            .opacity(isThere ? 1 : Self.faint)
            .onAppear {
                guard !isThere else { return }
                withAnimation(reducesMotion ? .easeOut(duration: 0.2) : .snappy(duration: 0.25)) { isThere = true }
            }
    }

    private var start: Double {
        let way = direction == .rightToLeft ? -Self.way : Self.way
        return switch side {
        case .after: way
        case .before: -way
        case nil: 0
        }
    }
}
