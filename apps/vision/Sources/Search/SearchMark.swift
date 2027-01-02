import SwiftUI

/// Something to look for that's offered below the empty field, as the keys go to it on a Mac.
enum SearchPick: Hashable {
    case topic(Topic.ID)
    case recent(String)

    /// Where the arrows lead from one of them. Nil is the field, above the first.
    static func step(_ steps: Int, from mark: Self?, in picks: [Self]) -> Self? {
        let next = (mark.flatMap(picks.firstIndex) ?? -1) + steps
        return next < 0 ? nil : picks.isEmpty ? nil : picks[min(next, picks.count - 1)]
    }
}

extension EnvironmentValues {
    /// Where the arrow keys are in what's offered. The field keeps the keyboard.
    @Entry var searchMark: SearchPick?
}

extension View {
    func showsMark(of pick: SearchPick) -> some View { modifier(ShowsMark(pick: pick)) }
}

private struct ShowsMark: ViewModifier {
    @Environment(\.searchMark) private var mark
    let pick: SearchPick

    func body(content: Content) -> some View {
        #if targetEnvironment(macCatalyst)
            content
                .id(pick)
                .accessibilityAddTraits(mark == pick ? .isSelected : [])
                .listRowBackground(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(mark == pick ? AnyShapeStyle(.quaternary) : AnyShapeStyle(.clear)))
        #else
            content
        #endif
    }
}

#if targetEnvironment(macCatalyst)
    /// Has the arrows and Return for what's offered while the person is in the system's field.
    /// SwiftUI's own key handlers hear nothing of keys the field takes. So these are commands of the
    /// navigation controller around both, which come first.
    struct SearchKeys: UIViewRepresentable {
        /// Whether there's anything to go to, and whether one is at it already.
        let isOn, hasMark: Bool
        let onStep: (Int) -> Void
        let onOpen: () -> Void

        func makeUIView(context: Context) -> Holder { Holder() }

        func updateUIView(_ view: Holder, context: Context) {
            (view.isOn, view.hasMark, view.onStep, view.onOpen) = (isOn, hasMark, onStep, onOpen)
            view.update()
        }

        static func dismantleUIView(_ view: Holder, coordinator: ()) { view.leave() }

        final class Holder: UIView {
            fileprivate static let all = NSMapTable<UINavigationController, Holder>.weakToWeakObjects()

            var (isOn, hasMark) = (false, false)
            var onStep: (Int) -> Void = { _ in }
            var onOpen: () -> Void = {}
            private weak var place: UINavigationController?
            private var given: [UIKeyCommand] = []

            override func didMoveToWindow() {
                super.didMoveToWindow()
                window == nil ? leave() : update()
            }

            func update() {
                guard window != nil else { return }
                let around = sequence(first: self as UIResponder) { $0.next }.lazy
                    .compactMap { $0 as? UINavigationController }.first
                if around !== place { leave() }
                place = around
                let wanted = isOn ? Self.arrows + (hasMark ? [Self.open] : []) : []
                guard wanted != given, let place else { return }
                given.forEach(place.removeKeyCommand)
                wanted.forEach(place.addKeyCommand)
                given = wanted
                Self.all.setObject(self, forKey: place)
            }

            func leave() {
                if let place {
                    given.forEach(place.removeKeyCommand)
                    Self.all.removeObject(forKey: place)
                }
                (place, given) = (nil, [])
            }

            private static let arrows = [
                command(UIKeyCommand.inputDownArrow, #selector(UINavigationController.goDownInSearch)),
                command(UIKeyCommand.inputUpArrow, #selector(UINavigationController.goUpInSearch)),
            ]
            private static let open = command("\r", #selector(UINavigationController.openInSearch))

            private static func command(_ key: String, _ action: Selector) -> UIKeyCommand {
                let command = UIKeyCommand(input: key, modifierFlags: [], action: action)
                command.wantsPriorityOverSystemBehavior = true
                return command
            }
        }
    }

    extension UINavigationController {
        private var searchKeys: SearchKeys.Holder? { SearchKeys.Holder.all.object(forKey: self) }

        @objc fileprivate func goDownInSearch() { searchKeys?.onStep(1) }
        @objc fileprivate func goUpInSearch() { searchKeys?.onStep(-1) }
        @objc fileprivate func openInSearch() { searchKeys?.onOpen() }
    }
#endif
