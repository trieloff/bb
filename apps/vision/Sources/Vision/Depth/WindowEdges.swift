import SwiftUI

/// How large a window is, for what's in it to know where it ends.
private struct MeasuresWindow: ViewModifier {
    @State private var size = CGSize.zero

    func body(content: Content) -> some View {
        content
            .environment(\.windowSize, size)
            .background {
                Color.clear.ignoresSafeArea()
                    .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
            }
    }
}

/// Gives a box the window's own round corner wherever it lies in one, as the glass doesn't cut it.
private struct MeetsWindow: ViewModifier {
    @Environment(\.windowSize) private var window
    @State private var corners = RectangleCornerRadii()

    /// What the system gives every window.
    private static let radius = 46.0

    func body(content: Content) -> some View {
        content
            .environment(\.boxCorners, corners)
            .onGeometryChange(for: RectangleCornerRadii.self) { [window] proxy in
                guard window != .zero else { return .init() }
                let place = proxy.frame(in: .global)
                let (left, right) = (place.minX < 1, place.maxX > window.width - 1)
                let (top, bottom) = (place.minY < 1, place.maxY > window.height - 1)
                func radius(_ isThere: Bool) -> Double { isThere ? Self.radius : 0 }
                return .init(
                    topLeading: radius(top && left), bottomLeading: radius(bottom && left),
                    bottomTrailing: radius(bottom && right), topTrailing: radius(top && right))
            } action: {
                corners = $0
            }
    }
}

extension EnvironmentValues {
    @Entry var windowSize = CGSize.zero
}

extension View {
    func measuresWindow() -> some View { modifier(MeasuresWindow()) }
    func meetsWindow() -> some View { modifier(MeetsWindow()) }
}
