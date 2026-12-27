#if os(iOS)
    import SwiftUI

    /// See `windowTheme`.
    struct WindowTheme: UIViewRepresentable {
        let theme: ColorScheme?

        func makeUIView(context: Context) -> Dresser { Dresser() }

        func updateUIView(_ dresser: Dresser, context: Context) {
            dresser.style = theme.map(UIUserInterfaceStyle.init) ?? .unspecified
        }

        final class Dresser: UIView {
            var style = UIUserInterfaceStyle.unspecified { didSet { if style != oldValue { dress() } } }

            override func didMoveToWindow() {
                super.didMoveToWindow()
                dress()
            }

            private func dress() {
                guard let window, window.overrideUserInterfaceStyle != style else { return }
                window.overrideUserInterfaceStyle = style
                // The clock would keep the colour it had.
                Task { window.rootViewController?.setNeedsStatusBarAppearanceUpdate() }
            }
        }
    }
#endif
