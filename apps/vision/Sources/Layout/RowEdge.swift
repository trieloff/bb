import SwiftUI

extension View {
    /// `ThreadEdge` for a row of a list, down all of the row. The list's own ground stays, also that
    /// of a row that's chosen. Outside of a list there's none. It goes outside of whatever moves the
    /// row's words, which it has its place from.
    func rowEdge(_ colours: SkyColours?) -> some View {
        background { if let colours { RowEdge(shade: colours.strip).accessibilityHidden(true) } }
    }

    /// Over the list's own ground, all across the row. With `listRowBackground`, a row that gets a
    /// ground once it's on the screen keeps the colours of then, whether it's light or dark later.
    func rowGround(_ shade: Shade?) -> some View {
        background { if let shade { RowGround(shade: shade).accessibilityHidden(true) } }
    }
}

private struct RowGround: UIViewRepresentable {
    let shade: Shade

    func makeUIView(context: Context) -> Ground { Ground() }

    func updateUIView(_ ground: Ground, context: Context) {
        let colour = UIColor(shade.resolve(in: context.environment))
        ground.atOnce { ground.fill.backgroundColor = colour.cgColor }
    }

    final class Ground: InRow {
        let fill = CALayer()

        override init(frame: CGRect) {
            super.init(frame: frame)
            layer.addSublayer(fill)
        }

        required init?(coder: NSCoder) { nil }

        override func fit(_ row: CGRect) { fill.frame = row }
    }
}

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

    final class Line: InRow {
        private let line = CALayer()
        /// Beside it on the accent colour of a chosen row, which may be the thread's.
        private let border = CALayer()
        private var isRightToLeft = false

        /// How far the words are from the line's outer edge. Only a Mac's rows go on beyond that.
        private static let margin = 20.0

        override init(frame: CGRect) {
            super.init(frame: frame)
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

        override func fit(_ row: CGRect) {
            var row = row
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
}

/// Behind the words of a row, and knows where all of the row is. SwiftUI only tells those where they
/// are themselves, not where the row ends.
private class InRow: UIView {
    /// The row gets its height only after its words were laid out.
    private var row: (cell: UIView, observation: NSKeyValueObservation)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
    }

    required init?(coder: NSCoder) { nil }

    /// Places its layers, for which the row is at this place.
    func fit(_ row: CGRect) {}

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
            if let cell = row?.cell { fit(convert(cell.bounds, from: cell)) }
        }
    }

    /// Layers would change in an animation of their own.
    func atOnce(_ change: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        change()
        CATransaction.commit()
    }
}
