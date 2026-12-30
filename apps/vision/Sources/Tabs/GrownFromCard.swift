import SwiftUI

extension EnvironmentValues {
    /// Where the pinned coordinators' cards are for the threads that grow out of them.
    @Entry var cardSpace: Namespace.ID?
}

extension View {
    /// A card its thread grows out of.
    @ViewBuilder
    func growsToThread(_ id: String, isOpen: Bool, in space: Namespace.ID?, corner: Double) -> some View {
        if let space { grows(id, isOpen: isOpen, in: space, corner: corner) } else { self }
    }

    /// Has a thread grow out of the card that opened it, if one did, and go back there.
    func grownFromCard(_ isFromCard: Bool, _ thread: ThreadReference, in space: Namespace.ID) -> some View {
        modifier(GrownFromCard(isFromCard: isFromCard, id: thread.threadID, space: space))
    }
}

private struct GrownFromCard: ViewModifier {
    let id: String
    let space: Namespace.ID
    /// As it was when the thread opened: with another transition it would begin anew.
    @State private var isFromCard: Bool

    init(isFromCard: Bool, id: String, space: Namespace.ID) {
        self.id = id
        self.space = space
        _isFromCard = State(initialValue: isFromCard)
    }

    func body(content: Content) -> some View {
        #if os(iOS) && !targetEnvironment(macCatalyst)
            if isFromCard {
                content.grown(from: id, in: space).background { StaysWhenPulled() }
            } else {
                content
            }
        #else
            content
        #endif
    }
}

#if os(iOS) && !targetEnvironment(macCatalyst)
    /// The system closes a page that grew when it's pulled down at its top. A thread is pulled
    /// down all the time, to read what came before. The system's gestures wait for this one
    /// to fail, and it only fails for a swipe to the side, so the way back from the edge stays.
    private struct StaysWhenPulled: UIViewControllerRepresentable {
        func makeUIViewController(context: Context) -> Guard { Guard() }

        func updateUIViewController(_ guardian: Guard, context: Context) {}

        final class Guard: UIViewController, UIGestureRecognizerDelegate {
            private let pull = UIPanGestureRecognizer()

            override func loadView() {
                view = UIView()
                view.isUserInteractionEnabled = false
            }

            override func viewWillAppear(_ animated: Bool) {
                super.viewWillAppear(animated)
                pull.delegate = self
                pull.cancelsTouchesInView = false
                navigationController?.view.addGestureRecognizer(pull)
            }

            override func viewDidDisappear(_ animated: Bool) {
                super.viewDidDisappear(animated)
                pull.view?.removeGestureRecognizer(pull)
            }

            func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
                let speed = pull.velocity(in: pull.view)
                return abs(speed.y) > abs(speed.x)
            }

            func gestureRecognizer(
                _ recognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
            ) -> Bool { true }

            /// The system's own are on a view around the thread. What's in it scrolls on.
            func gestureRecognizer(
                _ recognizer: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer
            ) -> Bool {
                guard other is UIPanGestureRecognizer, let place = other.view, !(place is UIScrollView) else {
                    return false
                }
                return view.isDescendant(of: place)
            }
        }
    }
#endif
