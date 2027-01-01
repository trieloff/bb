import SwiftUI

/// The small arrow beside what opens in place: it turns to point down. Only the arrow moves, not
/// what opens.
struct Turns: ViewModifier {
    @Environment(\.layoutDirection) private var direction
    let isOpen: Bool

    init(_ isOpen: Bool) { self.isOpen = isOpen }

    func body(content: Content) -> some View {
        // It points to where a line goes on, which may be the left.
        let down = direction == .rightToLeft ? -90.0 : 90
        content.animation(.unlessStill(.swap)) { $0.rotationEffect(.degrees(isOpen ? down : 0)) }
    }
}
