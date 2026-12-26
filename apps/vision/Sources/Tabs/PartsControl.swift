import SwiftUI

/// The system's segmented control with a sign and a number for each part of a row.
/// Nothing is chosen at first, and a tap on the one chosen lets go of it, neither of
/// which a picker can do.
struct PartsControl: UIViewRepresentable {
    struct Piece: Equatable {
        let part: ActivePart
        /// Nil while it isn't known.
        let count: Int?
    }

    let segments: [Piece]
    @Binding var chosen: ActivePart?

    func makeUIView(context: Context) -> Control { Control() }

    func updateUIView(_ control: Control, context: Context) {
        control.onChoose = { part in withAnimation(.snappy) { chosen = part } }
        control.show(segments, size: context.environment.dynamicTypeSize)
        control.choose(chosen)
    }

    /// Each takes a quarter, so that they're where they are in every row.
    func sizeThatFits(_ proposal: ProposedViewSize, uiView: Control, context: Context) -> CGSize? {
        let full = proposal.width ?? 280
        let share = Double(segments.count) / Double(ActivePart.allCases.count)
        return CGSize(width: full * share, height: max(uiView.intrinsicContentSize.height, 32))
    }

    final class Control: UISegmentedControl, UIGestureRecognizerDelegate {
        var onChoose: ((ActivePart?) -> Void)?
        private var segments: [Piece] = []
        private var size: DynamicTypeSize?
        /// The one chosen as a finger came down.
        private var before = UISegmentedControl.noSegment

        init() {
            super.init(frame: .zero)
            addAction(UIAction { [weak self] _ in self?.changed() }, for: .valueChanged)
            let tap = UITapGestureRecognizer(target: self, action: #selector(tapped))
            tap.cancelsTouchesInView = false
            tap.delegate = self
            addGestureRecognizer(tap)
            accessibilityIdentifier = "parts"
        }

        required init?(coder: NSCoder) { nil }

        func show(_ segments: [Piece], size: DynamicTypeSize) {
            guard segments != self.segments || size != self.size else { return }
            self.segments = segments
            self.size = size
            removeAllSegments()
            for (index, segment) in segments.enumerated() {
                insertSegment(with: image(of: segment), at: index, animated: false)
            }
        }

        func choose(_ part: ActivePart?) {
            let index = segments.firstIndex { $0.part == part } ?? Self.noSegment
            if index != selectedSegmentIndex { selectedSegmentIndex = index }
        }

        private func image(of segment: Piece) -> UIImage {
            let font = UIFont.preferredFont(forTextStyle: .subheadline).withWeight(.medium)
            let words = NSMutableAttributedString()
            let sign = UIImage(
                systemName: segment.part.symbol, withConfiguration: UIImage.SymbolConfiguration(font: font))
            if let sign { words.append(NSAttributedString(attachment: NSTextAttachment(image: sign))) }
            if let count = segment.count { words.append(NSAttributedString(string: "\u{2009} \(count)")) }
            words.addAttribute(.font, value: font, range: NSRange(location: 0, length: words.length))
            let drawn = UIGraphicsImageRenderer(size: words.size()).image { _ in words.draw(at: .zero) }
            #if os(visionOS)
                // On glass the system's own shade can hardly be read.
                let image = drawn.withTintColor(.white, renderingMode: .alwaysOriginal)
            #else
                let image = drawn.withRenderingMode(.alwaysTemplate)
            #endif
            image.accessibilityLabel = segment.part.spoken(segment.count)
            return image
        }

        private func changed() {
            onChoose?(segments.indices.contains(selectedSegmentIndex) ? segments[selectedSegmentIndex].part : nil)
        }

        /// The control says nothing of a tap on the one that's chosen.
        @objc private func tapped(_ tap: UITapGestureRecognizer) {
            guard before != Self.noSegment, bounds.width > 0 else { return }
            let place = tap.location(in: self).x / bounds.width * Double(numberOfSegments)
            let isMirrored = effectiveUserInterfaceLayoutDirection == .rightToLeft
            guard Int(isMirrored ? Double(numberOfSegments) - place : place) == before else { return }
            selectedSegmentIndex = Self.noSegment
            onChoose?(nil)
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch
        ) -> Bool {
            before = selectedSegmentIndex
            return true
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
        ) -> Bool { true }
    }
}

extension UIFont {
    fileprivate func withWeight(_ weight: UIFont.Weight) -> UIFont {
        let traits = [UIFontDescriptor.TraitKey.weight: weight]
        return UIFont(descriptor: fontDescriptor.addingAttributes([.traits: traits]), size: 0)
    }
}
