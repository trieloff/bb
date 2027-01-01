#if targetEnvironment(macCatalyst)
    import SwiftUI

    /// Has the split view it's behind become as high as its window together with that, not only
    /// once it's laid out.
    ///
    /// SwiftUI has a bar in the window's title only if the split view it's in is as high as the
    /// window, and looks again whenever the bar gets other traits. After a move to another screen it
    /// gets those with the next change of size. The window is as large as it'll be by then, but
    /// beside an inspector the split view was only laid out after that, and the title lost its
    /// buttons for good (`UINavigationController.managesWindowToolbar`, in macOS 27.0).
    struct FillsWindow: UIViewControllerRepresentable {
        func makeUIViewController(context: Context) -> Filler { Filler() }

        func updateUIViewController(_ filler: Filler, context: Context) {}

        final class Filler: UIViewController {
            override func loadView() {
                view = UIView()
                view.isUserInteractionEnabled = false
            }

            override func viewIsAppearing(_ animated: Bool) {
                super.viewIsAppearing(animated)
                fill()
            }

            override func viewDidLayoutSubviews() {
                super.viewDidLayoutSubviews()
                fill()
            }

            /// All views around it have to, or it stops at the first that doesn't.
            private func fill() {
                let split = parent?.children.lazy.compactMap { $0 as? UISplitViewController }.first
                var next = split?.viewIfLoaded
                while let view = next, !(view is UIWindow) {
                    let all: UIView.AutoresizingMask = [.flexibleWidth, .flexibleHeight]
                    if !view.autoresizingMask.contains(all) { view.autoresizingMask.formUnion(all) }
                    next = view.superview
                }
            }
        }
    }
#endif
