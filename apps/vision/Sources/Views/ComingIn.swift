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
                withAnimation(reducesMotion ? .swap : .place) { isThere = true }
            }
    }
}

/// Fades in where something has just made room for it.
struct FadesIn: ViewModifier {
    @State private var isThere: Bool

    /// Most of the way of what makes room.
    private static let pause = 0.1

    /// - Parameter isNew: false for what was there already.
    init(isNew: Bool = true) { _isThere = State(initialValue: !isNew) }

    func body(content: Content) -> some View {
        content.opacity(isThere ? 1 : 0)
            .onAppear { if !isThere { withAnimation(.swap.delay(Self.pause)) { isThere = true } } }
    }
}
