import SwiftUI

/// Has something new come in from a little beside its place. It's there from the start, for a
/// finger as well: only how it's drawn moves. What was there before goes at once, so nothing
/// depends on this coming to its end. With Reduce Motion it only fades in.
struct ComesIn: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    private let start: CGSize
    @State private var isThere: Bool

    /// From nothing, its place would be empty for a few frames.
    private static let faint = 0.5

    /// - Parameter isNew: false for what was there already, as when its view is made anew.
    init(from start: CGSize = .zero, isNew: Bool = true) {
        self.start = start
        _isThere = State(initialValue: !isNew)
    }

    func body(content: Content) -> some View {
        content
            .offset(isThere || reducesMotion ? .zero : start)
            .opacity(isThere ? 1 : Self.faint)
            .onAppear {
                guard !isThere else { return }
                withAnimation(reducesMotion ? .easeOut(duration: 0.2) : .snappy(duration: 0.25)) { isThere = true }
            }
    }
}
