#if targetEnvironment(macCatalyst)
    import SwiftUI

    /// A window on the Mac without a title bar: what's in it begins at its upper edge, and
    /// its three buttons lie over the sidebar.
    struct MacWindow: ViewModifier {
        func body(content: Content) -> some View {
            content
                .background { TitlebarRemover() }
                // Here the system would draw a line under each bar.
                .scrollEdgeEffectStyle(.soft, for: .top)
        }
    }

    private struct TitlebarRemover: UIViewRepresentable {
        func makeUIView(context: Context) -> Dresser { Dresser() }

        func updateUIView(_ dresser: Dresser, context: Context) {}

        final class Dresser: UIView {
            override func didMoveToWindow() {
                super.didMoveToWindow()
                guard let scene = window?.windowScene, let titlebar = scene.titlebar else { return }
                titlebar.titleVisibility = .hidden
                // An empty one has the system move the buttons in from the corner.
                let toolbar = NSToolbar()
                toolbar.displayMode = .iconOnly
                titlebar.toolbar = toolbar
                titlebar.toolbarStyle = .unifiedCompact
                titlebar.separatorStyle = .none
                scene.sizeRestrictions?.minimumSize = CGSize(width: 720, height: 520)
            }
        }
    }
#endif
