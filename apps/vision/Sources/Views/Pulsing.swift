import SwiftUI
import UIKit

/// Breathes while something goes on.
///
/// The layer does it, not SwiftUI. An animation of SwiftUI's that never ends takes along
/// whatever is laid out anew inside of it: a ring slid to its place and grew there.
struct Pulsing: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    let isOn: Bool

    func body(content: Content) -> some View {
        if isOn, !reducesMotion {
            // What's drawn beyond the edges, such as half of a line, shows as well.
            content.mask { Breath().padding(-12) }
        } else {
            content
        }
    }
}

/// Lets through more, then less, of what it masks.
private struct Breath: UIViewRepresentable {
    func makeUIView(context: Context) -> UIView { BreathView() }

    func updateUIView(_ view: UIView, context: Context) {}

    private final class BreathView: UIView {
        private static let key = "breath"

        init() {
            super.init(frame: .zero)
            backgroundColor = .black
            isUserInteractionEnabled = false
        }

        required init?(coder: NSCoder) { nil }

        override func layoutSubviews() {
            super.layoutSubviews()
            // As a mask it's never told of a window.
            guard UIView.areAnimationsEnabled, layer.animation(forKey: Self.key) == nil else { return }
            let breath = CABasicAnimation(keyPath: "opacity")
            breath.fromValue = 1
            breath.toValue = 0.45
            breath.duration = 0.9
            breath.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            breath.autoreverses = true
            breath.repeatCount = .infinity
            // Or it would be over once the app was in the background.
            breath.isRemovedOnCompletion = false
            layer.add(breath, forKey: Self.key)
        }
    }
}
