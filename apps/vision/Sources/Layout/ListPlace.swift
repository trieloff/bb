import SwiftUI

/// Where a tab's list is on an open iPhone Duo, whose page stays the same view in all of
/// them.
enum ListPlace: Equatable, Sendable {
    /// Upright, or above a talk: over the page, which keeps all of its width, for as long as it's
    /// needed.
    case over
    /// Lying down: beside the page, which keeps its width once the list is away.
    case beside
    /// Folded, each has a half, or the list needs no column.
    case folded

    /// No list is narrower.
    static let leastWidth = 200.0

    /// - Parameter window: with the room below the bars and the keyboard, which turn nothing.
    init(in window: CGSize, fold: Fold.Direction?, hasTalkBelow: Bool = false) {
        // Above a talk there's half of the height, and no flat half for the list.
        self = hasTalkBelow ? .over : fold != nil ? .folded : window.height > window.width ? .over : .beside
    }

    /// What to keep free at each side of the page. All that lies beside its lines is then as
    /// wide as the list, whether that's there, away or on its way.
    static func side(beside list: Double, at inset: Double) -> Double { max(0, list - inset) / 2 }
}

#if os(iOS)
    /// Tells the window's places where its lists go.
    struct FindsListPlace: ViewModifier {
        @Environment(AppPlaces.self) private var places
        @State private var size = CGSize.zero

        func body(content: Content) -> some View {
            content
                .background {
                    Color.clear.onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
                        .ignoresSafeArea()
                }
                .onChange(of: place, initial: true) { _, place in
                    if let place { places.putList(place) }
                }
        }

        private var place: ListPlace? {
            places.isStacked || size == .zero
                ? nil : ListPlace(in: size, fold: places.pose, hasTalkBelow: places.hasTalkBelow)
        }
    }

    /// Has the lines of a page beside a list stay as long as they are while the list comes and
    /// goes. They only move to the middle.
    struct KeepsWidth: ViewModifier {
        /// Whether that's where the list belongs, and whether it's there.
        let isBeside, isShown: Bool
        /// What it takes of the page's room, as last seen.
        @Binding var list: Double

        func body(content: Content) -> some View {
            // The system moves the page in steps of its own, so this goes by where it is.
            GeometryReader { proxy in
                let inset = proxy.safeAreaInsets.leading
                content
                    .safeAreaPadding(.horizontal, isBeside ? ListPlace.side(beside: list, at: inset) : 0)
                    .frame(width: proxy.size.width, height: proxy.size.height)
                    .onChange(of: isBeside && isShown ? inset : 0, initial: true) { _, inset in
                        // Without a list there's only the camera's side.
                        if inset > ListPlace.leastWidth { list = inset }
                    }
            }
        }
    }

    /// Has the system lay the list over the page it's in, or beside it. SwiftUI has a style for
    /// each, but with another style it makes the list and the page anew.
    struct LaysList: UIViewControllerRepresentable {
        let places: AppPlaces
        let tab: AppTab
        let isOver, isShown: Bool

        func makeUIViewController(context: Context) -> Layer { Layer(places, tab: tab) }

        func updateUIViewController(_ layer: Layer, context: Context) {
            layer.isOver = isOver
            layer.lay()
            guard layer.isShown != isShown else { return }
            layer.isShown = isShown
            layer.fade()
        }

        final class Layer: UIViewController {
            private let places: AppPlaces
            private let appTab: AppTab
            var isOver = false
            var isShown = false
            private var observation: NSKeyValueObservation?
            private var turns = 0

            init(_ places: AppPlaces, tab: AppTab) {
                (self.places, appTab) = (places, tab)
                super.init(nibName: nil, bundle: nil)
            }

            required init?(coder: NSCoder) { nil }

            /// It lies behind that, and stays there whatever page is open in it.
            private var split: UISplitViewController? {
                func find(in controllers: [UIViewController]) -> UISplitViewController? {
                    controllers.lazy.compactMap { $0 as? UISplitViewController ?? find(in: $0.children) }.first
                }
                return find(in: parent?.children ?? [])
            }

            override func loadView() {
                view = UIView()
                view.isUserInteractionEnabled = false
            }

            override func viewIsAppearing(_ animated: Bool) {
                super.viewIsAppearing(animated)
                // SwiftUI sets that of its style again with each change.
                observation = split?.observe(\.preferredSplitBehavior) { [weak self] _, _ in
                    MainActor.assumeIsolated { self?.lay() }
                }
                lay()
                showOrHide()
                // While the tab was out of view its list may have got another place, as when a talk
                // begins below the fold. The system closes it only now, and tells a moment later.
                Task {
                    try? await Task.sleep(for: .milliseconds(100))
                    guard view.window != nil else { return }
                    showOrHide()
                    places.settledTab = appTab
                }
            }

            override func viewWillTransition(
                to size: CGSize, with coordinator: any UIViewControllerTransitionCoordinator
            ) {
                super.viewWillTransition(to: size, with: coordinator)
                // In a tab out of view it may never end.
                guard viewIfLoaded?.window != nil else { return }
                places.isTurning = true
                turns += 1
                let turn = turns
                coordinator.animate(alongsideTransition: nil) { [weak self, places] _ in
                    // The system tells SwiftUI what it did a moment later.
                    Task {
                        try? await Task.sleep(for: .milliseconds(100))
                        if let self, turn != self.turns { return }
                        self?.showOrHide()
                        places.isTurning = false
                    }
                }
            }

            func lay() {
                let behavior: UISplitViewController.SplitBehavior = isOver ? .overlay : .tile
                guard let split, split.preferredSplitBehavior != behavior else { return }
                split.preferredSplitBehavior = behavior
            }

            /// The system pushes a list in and out with Reduce Motion, too.
            func fade() {
                guard UIAccessibility.isReduceMotionEnabled, !places.isTurning, view.window != nil,
                    let layer = split?.view.layer
                else { return }
                let fade = CATransition()
                fade.duration = 0.25
                layer.add(fade, forKey: nil)
                // By then it has begun.
                Task { layer.sublayers?.forEach(Self.still) }
            }

            private static func still(_ layer: CALayer) {
                // Not those by which the system keeps its glass over what's below it.
                for key in ["position", "bounds.origin", "bounds.size"] { layer.removeAnimation(forKey: key) }
                layer.sublayers?.forEach(still)
            }

            /// Undoes what the system did to the list by itself.
            private func showOrHide() {
                guard let split, view.window != nil,
                    (split.displayMode != .secondaryOnly) != isShown
                else { return }
                UIView.performWithoutAnimation { isShown ? split.show(.primary) : split.hide(.primary) }
            }
        }
    }
#endif
