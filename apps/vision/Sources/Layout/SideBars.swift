import SwiftUI

extension EnvironmentValues {
    /// Whether the system lays bars down the side of the window, as it does
    /// under the camera of an iPhone Duo.
    @Entry var barsRunDownSide = false
    /// Whether a bar fits in the room the camera takes anyway: down the side,
    /// or across the top of an open iPhone Duo held upright.
    @Entry var barsJoinCamera = false
    /// How much of the page's top the app's own title takes where they do.
    @Entry var titleHeight = 0.0
}

/// The room beside a page where the system's bar runs down the side. The bar has its buttons
/// at the top of it; the end is free.
struct BarColumn: Equatable, Sendable {
    /// How large the system makes its buttons there, and how far from the page.
    static let button = 48.0
    static let gap = 12.0

    let edge: HorizontalEdge

    /// Nil without room for a button.
    init?(insets: EdgeInsets) {
        guard max(insets.leading, insets.trailing) >= Self.gap + Self.button else { return nil }
        edge = insets.trailing >= insets.leading ? .trailing : .leading
    }
}

extension View {
    /// Tells the views in it where the system lays bars.
    func readsBarDirection() -> some View { modifier(BarDirection()) }

    /// Beside the camera of an iPhone Duo, the bar at the top goes away as one scrolls, and
    /// is there again on the way back to a list. If what's below it took its room
    /// meanwhile, all of it would move then.
    @ViewBuilder
    func keepsRoomForBar() -> some View {
        #if os(iOS)
            if #available(iOS 27.0, *) {
                toolbarMinimizationSafeAreaAdjustment(.disabled, for: .navigationBar)
            } else {
                self
            }
        #else
            self
        #endif
    }
}

private struct BarDirection: ViewModifier {
    func body(content: Content) -> some View {
        #if os(iOS)
            if #available(iOS 27.1, *) {
                BarDirectionReader(content: content)
            } else {
                content
            }
        #else
            content
        #endif
    }
}

#if os(iOS)
    @available(iOS 27.1, *)
    private struct BarDirectionReader<Content: View>: View {
        @Environment(\.toolbarVerticalEdge) private var edge
        @Environment(\.horizontalSizeClass) private var horizontal
        @Environment(\.verticalSizeClass) private var vertical
        @State private var isUpright = false
        let content: Content

        var body: some View {
            content
                .environment(\.barsRunDownSide, edge != nil)
                .environment(\.barsJoinCamera, edge != nil || (isOpenDuo && isUpright))
                .onGeometryChange(for: Bool.self) { proxy in
                    // The keyboard counts as a safe area, and turns nothing.
                    let insets = proxy.safeAreaInsets
                    return proxy.size.height + insets.top + insets.bottom > proxy.size.width
                } action: {
                    isUpright = $0
                }
        }

        /// No other iPhone has room both ways.
        private var isOpenDuo: Bool {
            UIDevice.current.userInterfaceIdiom == .phone
                && horizontal == .regular && vertical == .regular
        }
    }
#endif
