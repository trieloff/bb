import SwiftUI
import UIKit

extension EnvironmentValues {
    /// Which entries of a conversation have a view of UIKit's to themselves.
    #if os(visionOS)
        // What stands out of the window there does so only in its own view.
        @Entry var standingApart = StandingApart.none
    #elseif targetEnvironment(macCatalyst)
        @Entry var standingApart = StandingApart.all
    #else
        @Entry var standingApart = StandingApart.allButFirst
    #endif
    /// What the panels beside a conversation take of its width. What goes from edge to edge
    /// shows through them.
    @Entry var panels = EdgeInsets()
    /// Whether this is in such a view, where SwiftUI knows nothing of the scroll view around it.
    @Entry fileprivate(set) var isApart = false
}

enum StandingApart {
    case none, all
    /// Not those that show as the thread opens: such a view takes half as long again to make.
    case allButFirst
}

/// Has what's in it be laid out and drawn by itself, and out of the window while it's far
/// from view.
///
/// With every step of a scroll, and with whatever is made or changes, SwiftUI goes through all
/// that's alive in the same hosting view. In a long thread in a window as large as a Mac's
/// that's thousands of views and takes longer than a frame. A hosting view inside another is
/// passed over, but still goes through its own as it moves, unless it's out of the window.
///
/// It's as wide as the conversation, since a strip in it is, and nothing outside of a view gets
/// clicks.
struct Apart<Content: View>: View {
    @Environment(\.threadColumn) private var column
    @Environment(\.panels) private var panels
    @ViewBuilder let content: Content
    /// As it says itself, since nothing out here notices when it takes another one.
    @State private var height = 0.0

    var body: some View {
        Standing(content: content, height: height) { height = $0 }
            .padding(.leading, -column.lead - panels.leading)
            .padding(.trailing, -column.trail - panels.trailing)
    }
}

private struct Standing<Content: View>: UIViewControllerRepresentable {
    let content: Content
    /// Has it be measured again.
    let height: Double
    let tell: (Double) -> Void

    struct Whole: View {
        let content: Content
        let surroundings: EnvironmentValues
        let tell: (Double) -> Void

        var body: some View {
            let (column, panels) = (surroundings.threadColumn, surroundings.panels)
            content
                .fixedSize(horizontal: false, vertical: true)
                .onGeometryChange(for: Double.self) { $0.size.height } action: { tell($0) }
                .padding(.leading, column.lead)
                .padding(.trailing, column.trail)
                .safeAreaPadding(.leading, panels.leading)
                .safeAreaPadding(.trailing, panels.trailing)
                .frame(maxHeight: .infinity, alignment: .top)
                .environment(\.isApart, true)
                .environment(\.self, surroundings)
        }
    }

    final class Stand: UIViewController, RowStand {
        private let host: UIHostingController<Whole>
        private var start = ContinuousClock.now

        init(_ whole: Whole) {
            host = UIHostingController(rootView: whole)
            super.init(nibName: nil, bundle: nil)
            host.view.backgroundColor = .clear
            host.safeAreaRegions = []
            addChild(host)
            view.addSubview(host.view)
            host.didMove(toParent: self)
        }

        required init?(coder: NSCoder) { nil }

        override func viewDidLayoutSubviews() {
            super.viewDidLayoutSubviews()
            host.view.frame = view.bounds
        }

        func show(_ whole: Whole) { host.rootView = whole }

        func height(in width: Double) -> Double {
            host.sizeThatFits(in: CGSize(width: width, height: 0)).height
        }

        var isShown: Bool { host.view.superview != nil }

        func standAnew() {
            start = .now
            stand(near: true)
        }

        func stand(near isNear: Bool) {
            guard isNear != isShown else { return }
            if isNear {
                host.view.frame = view.bounds
                view.addSubview(host.view)
            } else if start.duration(to: .now) > .standFirst, !host.view.hasFocus {
                host.view.removeFromSuperview()
            }
        }
    }

    func makeUIViewController(context: Context) -> Stand {
        let stand = Stand(whole(in: context))
        context.environment.rowPlace?.stand = stand
        return stand
    }

    func updateUIViewController(_ stand: Stand, context: Context) { stand.show(whole(in: context)) }

    func sizeThatFits(_ proposal: ProposedViewSize, uiViewController stand: Stand, context: Context) -> CGSize? {
        guard let width = proposal.width, width > 0, width.isFinite else { return nil }
        return CGSize(width: width, height: stand.height(in: width))
    }

    private func whole(in context: Context) -> Whole {
        Whole(content: content, surroundings: context.environment, tell: tell)
    }
}

extension Duration {
    /// It's made ahead to be ready in time, and what it shows takes a moment to come.
    static let standFirst = Duration.milliseconds(1500)
}

extension UIView {
    /// Whether the person writes or has words selected in it, which would be lost.
    fileprivate var hasFocus: Bool { isFirstResponder || subviews.contains(where: \.hasFocus) }
}

extension View {
    /// Tells where in the conversation this is, now and whenever that changes.
    func tellsNearness(_ action: @escaping (Nearness) -> Void) -> some View {
        modifier(TellsNearness(action: action))
    }
}

private struct TellsNearness: ViewModifier {
    @Environment(\.isApart) private var isApart
    @Environment(\.rowPlace) private var place
    let action: (Nearness) -> Void

    func body(content: Content) -> some View {
        if isApart, let place {
            content.onChange(of: place.nearness, initial: true) { _, nearness in action(nearness) }
        } else {
            content.onGeometryChange(for: Nearness.self, of: Nearness.init, action: action)
        }
    }
}
