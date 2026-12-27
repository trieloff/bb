import SwiftUI
import UIKit

#if os(iOS)
    import VisionKit
#endif

/// A picture that fits the room there is. Two fingers or two taps go closer to it.
struct ZoomingPicture: UIViewRepresentable {
    let picture: UIImage
    /// One that's out of sight goes back to where it began.
    var isInFront = true
    /// Whether to choose words in it, rather than to move it.
    var readsWords = false
    var onTap: () -> Void = {}
    /// Whether it's looked at more closely than it fits.
    var onZoom: (Bool) -> Void = { _ in }
    /// Whether there are words in it.
    var onWords: (Bool) -> Void = { _ in }

    func makeUIView(context: Context) -> ZoomingView { ZoomingView() }

    func updateUIView(_ view: ZoomingView, context: Context) {
        (view.onTap, view.onZoom, view.onWords) = (onTap, onZoom, onWords)
        view.show(picture)
        view.isInFront = isInFront
        view.readsWords = readsWords
    }
}

final class ZoomingView: UIScrollView, UIScrollViewDelegate {
    var onTap: () -> Void = {}
    var onZoom: (Bool) -> Void = { _ in }
    var onWords: (Bool) -> Void = { _ in }
    private let image = UIImageView()
    /// The room it was fitted into last.
    private var room = CGSize.zero
    private var wasCloser = false
    #if os(iOS)
        private let words = ImageAnalysisInteraction()
        private var reading: Task<Void, Never>?
    #endif

    var isInFront = true {
        didSet {
            guard isInFront != oldValue else { return }
            if isInFront { readPicture() } else { setZoomScale(minimumZoomScale, animated: false) }
        }
    }

    var readsWords = false {
        didSet {
            guard readsWords != oldValue else { return }
            #if os(iOS)
                words.preferredInteractionTypes = readsWords ? [.textSelection, .dataDetectors] : []
                words.selectableItemsHighlighted = readsWords
            #endif
        }
    }

    init() {
        super.init(frame: .zero)
        delegate = self
        (showsHorizontalScrollIndicator, showsVerticalScrollIndicator) = (false, false)
        contentInsetAdjustmentBehavior = .never
        backgroundColor = .clear
        image.isUserInteractionEnabled = true
        image.accessibilityIgnoresInvertColors = true
        addSubview(image)
        let twice = UITapGestureRecognizer(target: self, action: #selector(goCloser))
        twice.numberOfTapsRequired = 2
        let once = UITapGestureRecognizer(target: self, action: #selector(tap))
        once.require(toFail: twice)
        [twice, once].forEach(addGestureRecognizer)
        #if os(iOS)
            words.preferredInteractionTypes = []
            words.allowLongPressForDataDetectorsInTextMode = false
            image.addInteraction(words)
        #endif
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("It's made in code.") }

    func show(_ picture: UIImage) {
        guard image.image !== picture else { return }
        let isSharper = image.image.map { $0.shape.isClose(to: picture.shape) } ?? false
        image.image = picture
        // One with more to see in it takes the other's place as it is.
        if !isSharper {
            room = .zero
            setNeedsLayout()
        }
        if isInFront { readPicture() }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard let picture = image.image, bounds.width > 0, bounds.height > 0 else { return }
        if bounds.size != room {
            room = bounds.size
            (minimumZoomScale, maximumZoomScale) = (1, 1)
            zoomScale = 1
            let shape = picture.shape
            // A tiny one isn't blown up to all of the window.
            let width = min(room.width, room.height * shape, max(240, picture.size.width * 2))
            image.bounds = CGRect(x: 0, y: 0, width: width, height: width / shape)
            image.frame.origin = .zero
            contentSize = image.frame.size
            // Until its own points show, and a little more.
            maximumZoomScale = max(4, picture.size.width / width * 1.5)
        }
        center()
    }

    /// In the middle of what room is left.
    private func center() {
        let (beside, above) = (
            max(0, room.width - contentSize.width) / 2, max(0, room.height - contentSize.height) / 2
        )
        let inset = UIEdgeInsets(top: above, left: beside, bottom: above, right: beside)
        if contentInset != inset { contentInset = inset }
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { image }

    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        center()
        if wasCloser != isCloser {
            wasCloser = isCloser
            onZoom(isCloser)
        }
    }

    private var isCloser: Bool { zoomScale > minimumZoomScale * 1.01 }

    /// As far as it's whole, a move is for what's around it: to go to the next, or to put it
    /// away. To switch its own off instead isn't up to it: UIKit switches that on again.
    override func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
        if gesture === panGestureRecognizer, !isCloser { return false }
        return super.gestureRecognizerShouldBegin(gesture)
    }

    @objc private func tap() { onTap() }

    /// To where it's tapped, so that at least the window is filled, or back.
    @objc private func goCloser(_ gesture: UITapGestureRecognizer) {
        guard !isCloser else { return setZoomScale(minimumZoomScale, animated: true) }
        let whole = image.bounds.size
        let fills = max(room.width / whole.width, room.height / whole.height)
        let scale = min(max(fills, 2.5), maximumZoomScale)
        let size = CGSize(width: room.width / scale, height: room.height / scale)
        let point = gesture.location(in: image)
        zoom(
            to: CGRect(
                x: point.x - size.width / 2, y: point.y - size.height / 2, width: size.width,
                height: size.height), animated: true)
    }

    /// Looks for words, so that they can be chosen if the person wants that.
    private func readPicture() {
        #if os(iOS)
            reading?.cancel()
            words.analysis = nil
            guard ImageAnalyzer.isSupported, let picture = image.image else { return }
            reading = Task { [weak self] in
                // Not of one that's only passed by.
                try? await Task.sleep(for: .milliseconds(400))
                guard !Task.isCancelled else { return }
                let analysis = try? await Self.analyzer.analyze(
                    picture, configuration: .init([.text, .machineReadableCode]))
                guard !Task.isCancelled, let self, let analysis else { return }
                words.analysis = analysis
                onWords(analysis.hasResults(for: [.text, .machineReadableCode]))
            }
        #endif
    }

    #if os(iOS)
        private static let analyzer = ImageAnalyzer()
    #endif
}

extension UIImage {
    /// Its width by its height.
    fileprivate var shape: Double { size.height > 0 ? size.width / size.height : 1 }
}

extension Double {
    fileprivate func isClose(to other: Double) -> Bool { abs(self - other) < 0.01 * other }
}
