import SwiftUI

/// The room that sidebars floating over a window take beside what's below them.
/// Whether they're there or not, all below stays where it is: only another size
/// of the window moves it.
struct FloatingRoom: Equatable, Sendable {
    /// How wide a sidebar is, and what's free around it.
    #if targetEnvironment(macCatalyst)
        static let sidebar = 290.0
        static let margin = 8.0
        static let corner = 18.0
        private static let both = 1040.0
    #else
        static let sidebar = 320.0
        static let margin = 10.0
        static let corner = 30.0
        private static let both = 1180.0
    #endif

    /// What's kept free at each side: nothing where they lie over the thread.
    let side: Double

    init(in window: Double) { side = window >= Self.both ? Self.sidebar + 2 * Self.margin : 0 }

    /// Whether both have room beside the thread.
    var isBeside: Bool { side > 0 }
}

extension EnvironmentValues {
    /// Nil where the system places the sidebars.
    @Entry var floatingRoom: FloatingRoom?
    /// What the sidebars that are there take of a bar's width.
    @Entry var barInsets = BarInsets()
}

struct BarInsets: Equatable, Sendable {
    var leading = 0.0
    var trailing = 0.0
}

/// Keeps a view where it is as sidebars come and go, which only move the bar's
/// buttons.
struct KeepsPlace: ViewModifier {
    @Environment(\.floatingRoom) private var room
    /// Whether it goes below the sidebars and keeps clear of them itself.
    var isWide = false

    func body(content: Content) -> some View {
        content
            .padding(.horizontal, isWide ? 0 : room?.side ?? 0)
            .ignoresSafeArea(.container, edges: room == nil ? [] : .horizontal)
            #if os(iOS)
                .background { if room != nil { BarRoom() } }
            #endif
    }
}

#if os(iOS)
    /// Has the bar's buttons make way for the sidebars. SwiftUI's own safe area
    /// doesn't reach a bar.
    private struct BarRoom: UIViewControllerRepresentable {
        func makeUIViewController(context: Context) -> Mover { Mover() }

        func updateUIViewController(_ mover: Mover, context: Context) {
            mover.insets = context.environment.barInsets
        }

        final class Mover: UIViewController {
            var insets = BarInsets() { didSet { if insets != oldValue { move() } } }

            override func loadView() {
                view = UIView()
                view.isUserInteractionEnabled = false
            }

            override func didMove(toParent parent: UIViewController?) {
                super.didMove(toParent: parent)
                #if targetEnvironment(macCatalyst)
                    // The system would take it apart for a toolbar of the Mac's.
                    navigationController?.navigationBar.preferredBehavioralStyle = .pad
                #endif
                move()
            }

            override func viewWillAppear(_ animated: Bool) {
                super.viewWillAppear(animated)
                move()
            }

            private func move() {
                guard let navigation = navigationController else { return }
                let edges = UIEdgeInsets(
                    top: 0, left: insets.leading, bottom: 0, right: insets.trailing)
                guard navigation.additionalSafeAreaInsets != edges else { return }
                guard viewIfLoaded?.window != nil else {
                    navigation.additionalSafeAreaInsets = edges
                    return
                }
                UIView.animate(springDuration: 0.35) {
                    navigation.additionalSafeAreaInsets = edges
                    navigation.view.layoutIfNeeded()
                }
            }
        }
    }
#endif
