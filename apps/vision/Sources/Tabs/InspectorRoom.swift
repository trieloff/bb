import SwiftUI

/// What a Mac's window has beside its inspector. The thread goes on below that and is only
/// told by the system how much of it is covered. At times it isn't told, and then its words
/// would be in the middle of all of it, with their end under the inspector.
struct InspectorRoom: Equatable, Sendable {
    /// How wide the window is, and how much of that the inspector takes.
    var window = 0.0
    var inspector = 0.0

    /// What's still to be kept free at the end of something that would end at `end`, counted
    /// from the window's leading edge. None if it was told.
    func missing(at end: Double) -> Double {
        guard window > 0, inspector > 0 else { return 0 }
        return min(inspector, max(0, end - (window - inspector)))
    }
}

extension EnvironmentValues {
    /// Nil without an inspector.
    @Entry var inspectorRoom: InspectorRoom?
}

/// Keeps what's in a window clear of its inspector, whether the system says how much that
/// covers or not. What ignores the safe area goes on below it all the same.
struct ClearOfInspector: ViewModifier {
    @Environment(\.inspectorRoom) private var room

    func body(content: Content) -> some View {
        // Kept in a state, what's missing would be there for a while after the system has told.
        GeometryReader { proxy in
            // By its place in the window it would seem to be elsewhere while it's pushed in.
            let end = proxy.safeAreaInsets.leading + proxy.size.width
            content
                .safeAreaPadding(.trailing, room?.missing(at: end) ?? 0)
                .frame(width: proxy.size.width, height: proxy.size.height)
        }
    }
}
