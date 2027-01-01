import SwiftUI

extension View {
    /// Over the list's own ground, all across the row. With `listRowBackground`, a row that gets a
    /// ground once it's on the screen keeps the colours of then, whether it's light or dark later.
    func rowGround(_ shade: Shade?) -> some View {
        background { if let shade { RowGround(shade: shade).accessibilityHidden(true) } }
    }
}

/// Behind the words of a row, and knows where all of the row is. SwiftUI only tells those where they
/// are themselves, not where the row ends.
private struct RowGround: UIViewRepresentable {
    let shade: Shade

    func makeUIView(context: Context) -> Ground { Ground() }

    func updateUIView(_ ground: Ground, context: Context) {
        ground.fill(with: UIColor(shade.resolve(in: context.environment)))
    }

    final class Ground: UIView {
        private let fill = CALayer()
        /// The row gets its height only after its words were laid out.
        private var row: (cell: UIView, observation: NSKeyValueObservation)?

        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
            layer.addSublayer(fill)
        }

        required init?(coder: NSCoder) { nil }

        func fill(with colour: UIColor) { atOnce { fill.backgroundColor = colour.cgColor } }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            var parent = superview
            while let view = parent, !(view is UICollectionViewCell) { parent = view.superview }
            row = window == nil
                ? nil
                : parent.map { cell in
                    (cell, cell.layer.observe(\.bounds) { [weak self] _, _ in
                        MainActor.assumeIsolated { self?.setNeedsLayout() }
                    })
                }
            setNeedsLayout()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            atOnce {
                layer.isHidden = row == nil
                if let cell = row?.cell { fill.frame = convert(cell.bounds, from: cell) }
            }
        }

        /// Layers would change in an animation of their own.
        private func atOnce(_ change: () -> Void) {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            change()
            CATransaction.commit()
        }
    }
}
