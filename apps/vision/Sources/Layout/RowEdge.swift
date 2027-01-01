import SwiftUI

extension View {
    /// `ThreadEdge` for a row of a list, down all of the row. The list's own ground stays, also that
    /// of a row that's chosen. Outside of a list there's none. It goes outside of whatever moves the
    /// row's words, which it has its place from.
    func rowEdge(_ colours: SkyColours?) -> some View {
        background { if let colours { RowEdge(shade: colours.strip).accessibilityHidden(true) } }
    }
}

/// SwiftUI only tells a row's words where they are, not where the row ends.
private struct RowEdge: UIViewRepresentable {
    let shade: Shade

    func makeUIView(context: Context) -> Line { Line() }

    func updateUIView(_ line: Line, context: Context) {
        let environment = context.environment
        line.show(
            UIColor(shade.resolve(in: environment)),
            isRightToLeft: environment.layoutDirection == .rightToLeft,
            isOnAccent: environment.backgroundProminence == .increased)
    }

    final class Line: UIView {
        private let line = CALayer()
        /// Beside it on the accent colour of a chosen row, which may be the thread's.
        private let border = CALayer()
        private var isRightToLeft = false
        /// The row gets its height only after its words were laid out.
        private var row: (cell: UIView, observation: NSKeyValueObservation)?

        /// How far the words are from the line's outer edge. Only a Mac's rows go on beyond that.
        private static let margin = 20.0

        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
            border.backgroundColor = UIColor.white.cgColor
            layer.addSublayer(border)
            layer.addSublayer(line)
        }

        required init?(coder: NSCoder) { nil }

        func show(_ colour: UIColor, isRightToLeft: Bool, isOnAccent: Bool) {
            atOnce {
                line.backgroundColor = colour.cgColor
                border.isHidden = !isOnAccent
            }
            guard isRightToLeft != self.isRightToLeft else { return }
            self.isRightToLeft = isRightToLeft
            setNeedsLayout()
        }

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
                guard let cell = row?.cell else { return }
                var row = convert(cell.bounds, from: cell)
                #if targetEnvironment(macCatalyst)
                    row = row.intersection(bounds.insetBy(dx: -Self.margin, dy: -.greatestFiniteMagnitude / 4))
                #endif
                func along(_ width: Double) -> CGRect {
                    CGRect(
                        x: isRightToLeft ? row.maxX - width : row.minX, y: row.minY, width: width, height: row.height)
                }
                line.frame = along(ThreadEdge.inRows)
                border.frame = along(ThreadEdge.inRows + 1)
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
