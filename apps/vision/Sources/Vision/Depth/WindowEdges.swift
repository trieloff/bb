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

/// A window's round corners. The glass doesn't cut a box there.
enum WindowCorner {
    /// What the system gives every window.
    static let radius = 46.0

    /// How much of its depth a box has that scrolls through one, from 0 to 1.
    static func share(of place: CGRect, in window: CGSize) -> Double {
        let side = min(place.minX, window.width - place.maxX)
        guard window != .zero, side < radius else { return 1 }
        let across = radius - max(0, side)
        let cut = radius - (radius * radius - across * across).squareRoot()
        let room = min(place.minY, window.height - place.maxY) - cut
        return min(1, max(0, room / 40))
    }
}

/// While the window cuts it there, what lies below the box shows, which the glass does cut.
struct ShutsInCorners: ViewModifier {
    @Environment(\.windowSize) private var window
    @State private var share = 1.0

    func body(content: Content) -> some View {
        content
            .environment(\.boxShare, share)
            .onGeometryChange(for: Double.self) { [window] in
                WindowCorner.share(of: $0.frame(in: .global), in: window)
            } action: {
                share = $0
            }
    }
}

/// Gives a box the window's own round corner wherever it lies in one.
private struct MeetsWindow: ViewModifier {
    @Environment(\.windowSize) private var window
    @State private var corners = RectangleCornerRadii()

    func body(content: Content) -> some View {
        content
            .environment(\.boxCorners, corners)
            .onGeometryChange(for: RectangleCornerRadii.self) { [window] proxy in
                guard window != .zero else { return .init() }
                let place = proxy.frame(in: .global)
                let (left, right) = (place.minX < 1, place.maxX > window.width - 1)
                let (top, bottom) = (place.minY < 1, place.maxY > window.height - 1)
                func radius(_ isThere: Bool) -> Double { isThere ? WindowCorner.radius : 0 }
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
