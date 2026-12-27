import SwiftUI

/// The room that a window's own three buttons take on the Mac, where they lie over
/// what's in it.
enum WindowButtons {
    #if targetEnvironment(macCatalyst)
        static let width = 78.0
    #else
        static let width = 0.0
    #endif
}

extension View {
    /// Has nothing but the buttons of a bar be seen, as elsewhere. On the Mac the system
    /// would draw bands with hard edges behind them and behind what's below.
    func showsOnlyBarButtons() -> some View {
        #if targetEnvironment(macCatalyst)
            toolbarBackgroundVisibility(.hidden, for: .navigationBar)
                .scrollEdgeEffectHidden(true, for: .all)
                .overlay { TopFade() }
        #else
            self
        #endif
    }

    /// Has what scrolls fade out behind a bar at the lower edge.
    func fadesWhatIsBehind() -> some View {
        #if targetEnvironment(macCatalyst)
            background {
                Rectangle().fill(Shade.ground)
                    .mask { LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .center) }
                    .ignoresSafeArea()
            }
        #else
            self
        #endif
    }
}

#if targetEnvironment(macCatalyst)
    /// Has what scrolls fade out under the bar, and under the window's buttons.
    private struct TopFade: View {
        var body: some View {
            GeometryReader { proxy in
                let height = proxy.safeAreaInsets.top
                Rectangle().fill(Shade.ground)
                    .mask {
                        LinearGradient(
                            stops: [
                                .init(color: .black, location: 0.55),
                                .init(color: .black.opacity(0.9), location: 0.75),
                                .init(color: .clear, location: 1),
                            ], startPoint: .top, endPoint: .bottom)
                    }
                    .frame(height: height + 12)
                    .offset(y: -height)
            }
            // The bar keeps clear of the window's buttons, what scrolls doesn't.
            .ignoresSafeArea(.container, edges: .horizontal)
            .allowsHitTesting(false)
        }
    }
#endif
