import SwiftUI
import UIKit

/// Keeps what a person looks at in place while a conversation changes: the
/// end while they are there, otherwise what they read.
///
/// SwiftUI's own anchors aren't up to it. They go back to the end until the
/// first scroll, even if what was just opened is above it, and let everything
/// slide down when earlier entries come in.
@MainActor
final class ScrollKeeper {
    enum Growth {
        case atStart, atEnd
        /// In an entry the person opened, wherever it is.
        case inside
    }

    /// Says where what changed the size is.
    var takeGrowth: () -> Growth = { .atEnd }
    /// What decides where the end is.
    private struct Room: Equatable {
        let content, height, top, bottom: Double

        @MainActor
        init(_ scroll: UIScrollView) {
            let inset = scroll.adjustedContentInset
            content = scroll.contentSize.height
            height = scroll.bounds.height
            top = inset.top
            bottom = inset.bottom
        }

        var end: Double { max(-top, content + bottom - height) }
    }

    private weak var scroll: UIScrollView?
    private var room: Room?
    private var observations: [NSKeyValueObservation] = []
    private var isAtEnd = true
    /// On the way there, which takes a moment.
    private var isGoingToEnd = false

    /// How close to the end still counts as being there.
    static let slack = 40.0

    func goToEnd() {
        guard let scroll else { return }
        isGoingToEnd = true
        scroll.setContentOffset(CGPoint(x: scroll.contentOffset.x, y: Room(scroll).end), animated: true)
    }

    /// The scroll view got another size, which UIKit doesn't tell observers.
    fileprivate func roomChanged() {
        if let scroll { keepEnd(of: scroll) }
    }

    fileprivate func hold(_ scroll: UIScrollView?) {
        guard scroll !== self.scroll || observations.isEmpty else { return }
        observations = []
        self.scroll = scroll
        guard let scroll else { return }
        observations = [
            scroll.observe(\.contentSize, options: [.old, .new]) { [weak self] scroll, change in
                MainActor.assumeIsolated {
                    let growth = (change.newValue?.height ?? 0) - (change.oldValue?.height ?? 0)
                    if growth != 0 { self?.contentGrew(by: growth, in: scroll) }
                }
            },
            scroll.observe(\.contentInset, options: [.old, .new]) { [weak self] scroll, change in
                MainActor.assumeIsolated {
                    if change.newValue != change.oldValue { self?.keepEnd(of: scroll) }
                }
            },
            scroll.observe(\.bounds, options: [.old, .new]) { [weak self] scroll, change in
                MainActor.assumeIsolated {
                    if change.newValue?.origin != change.oldValue?.origin { self?.note(scroll) }
                }
            },
        ]
        keepEnd(of: scroll)
    }

    private func contentGrew(by growth: Double, in scroll: UIScrollView) {
        switch takeGrowth() {
        case .atStart where !isAtEnd:
            move(scroll, to: scroll.bounds.minY + growth)
        case .inside:
            // Closing something may leave nothing below.
            move(scroll, to: min(scroll.bounds.minY, Room(scroll).end))
        default:
            keepEnd(of: scroll)
        }
        settle(scroll)
    }

    private func keepEnd(of scroll: UIScrollView) {
        // A finger on it decides where it goes.
        if isAtEnd, !scroll.isTracking { move(scroll, to: Room(scroll).end) }
        if isGoingToEnd { goToEnd() }
        settle(scroll)
    }

    /// Setting the offset instead would end a scroll that still runs out.
    private func move(_ scroll: UIScrollView, to place: Double) {
        if scroll.bounds.minY != place { scroll.bounds.origin.y = place }
    }

    private func settle(_ scroll: UIScrollView) {
        room = Room(scroll)
        note(scroll)
    }

    /// The offset may change along with the room before that is announced. Then
    /// it says nothing about where the person went.
    private func note(_ scroll: UIScrollView) {
        let room = Room(scroll)
        guard room == self.room || scroll.isTracking || scroll.isDecelerating else { return }
        isAtEnd = scroll.bounds.minY >= room.end - Self.slack
        if isAtEnd || scroll.isTracking { isGoingToEnd = false }
    }
}

/// A view a keeper needs in two places: in the scroll view's content, to get
/// hold of it, and behind it, to learn of its size as soon as it changes.
struct ScrollKeeperPlace: UIViewRepresentable {
    let keeper: ScrollKeeper
    var isBehind = false

    func makeUIView(context: Context) -> UIView {
        isBehind ? RoomView(keeper) : ContentView(keeper)
    }

    func updateUIView(_ view: UIView, context: Context) {}

    private class PlaceView: UIView {
        let keeper: ScrollKeeper

        init(_ keeper: ScrollKeeper) {
            self.keeper = keeper
            super.init(frame: .zero)
            isUserInteractionEnabled = false
        }

        required init?(coder: NSCoder) { nil }
    }

    private final class ContentView: PlaceView {
        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window != nil else { return }
            var view = superview
            while let candidate = view, !(candidate is UIScrollView) { view = candidate.superview }
            keeper.hold(view as? UIScrollView)
        }
    }

    private final class RoomView: PlaceView {
        override func layoutSubviews() {
            super.layoutSubviews()
            keeper.roomChanged()
        }
    }
}
