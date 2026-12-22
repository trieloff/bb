import SwiftUI

extension EnvironmentValues {
    /// Whether the system lays bars down the side of the window, as it does
    /// under the camera of an iPhone Duo.
    @Entry var barsRunDownSide = false
}

extension View {
    /// Tells the views in it whether bars run down the side.
    func readsBarDirection() -> some View { modifier(BarDirection()) }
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
        let content: Content

        var body: some View { content.environment(\.barsRunDownSide, edge != nil) }
    }
#endif
