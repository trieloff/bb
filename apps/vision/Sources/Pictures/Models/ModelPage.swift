import SceneKit
import SwiftUI

/// A 3D model as large as the window. A finger or the pointer turns it, a pinch goes closer, and
/// two taps set it back.
struct ModelPage: View {
    let file: URL
    /// One that's out of sight lets go of all it holds.
    let isInFront: Bool
    var onTap: () -> Void = {}
    /// Whether it's looked at more closely than it fits.
    var onZoom: (Bool) -> Void = { _ in }
    @State private var model: ModelScene?
    @State private var failure: String?

    var body: some View {
        ZStack {
            if let model {
                ModelStage(model: model, onTap: onTap, onZoom: onZoom)
            } else if let failure {
                MediaNote(showing: .model, words: failure)
            } else {
                ProgressView()
            }
        }
        .task(id: isInFront) {
            guard isInFront else { return model = nil }
            do {
                let found = try await ModelStudio.shared.scene(of: file)
                if !Task.isCancelled { (model, failure) = (found, nil) }
            } catch {
                failure =
                    error as? ModelParts.Failure == .tooMuch ? "Too much for this device" : "Can’t be shown"
            }
        }
    }
}

/// Why there's nothing to see.
struct MediaNote: View {
    let showing: Showing
    let words: String

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: showing.symbol).font(.largeTitle)
            Text(words).font(.subheadline)
        }
        .foregroundStyle(Shade.softWords)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("media-note")
    }
}

private struct ModelStage: UIViewRepresentable {
    let model: ModelScene
    let onTap: () -> Void
    let onZoom: (Bool) -> Void

    func makeUIView(context: Context) -> TurningView { TurningView(model) }

    func updateUIView(_ view: TurningView, context: Context) { (view.onTap, view.onZoom) = (onTap, onZoom) }

    static func dismantleUIView(_ view: TurningView, coordinator: ()) { view.scene = nil }
}

final class TurningView: SCNView, UIGestureRecognizerDelegate {
    var onTap: () -> Void = {}
    var onZoom: (Bool) -> Void = { _ in }
    private let model: ModelScene
    private let turning = UIPanGestureRecognizer()
    private let pinch = UIPinchGestureRecognizer()
    private var began = (around: Float(0), above: Float(0), distance: Float(0))
    private var wasCloser = false

    init(_ model: ModelScene) {
        self.model = model
        super.init(frame: .zero, options: nil)
        model.reset()
        scene = model.scene
        pointOfView = model.eye
        backgroundColor = .clear
        antialiasingMode = .multisampling4X
        turning.addTarget(self, action: #selector(turn))
        turning.maximumNumberOfTouches = 1
        turning.delegate = self
        pinch.addTarget(self, action: #selector(comeCloser))
        let twice = UITapGestureRecognizer(target: self, action: #selector(goBack))
        twice.numberOfTapsRequired = 2
        let once = UITapGestureRecognizer(target: self, action: #selector(tap))
        once.require(toFail: twice)
        [turning, pinch, twice, once].forEach(addGestureRecognizer)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("It's made in code.") }

    override func layoutSubviews() {
        super.layoutSubviews()
        // All of it has to fit the shorter side.
        model.eye.camera?.projectionDirection = bounds.width < bounds.height ? .horizontal : .vertical
    }

    // MARK: - What a hand does

    private var isCloser: Bool { model.eye.simdPosition.z < ModelScene.distance * 0.99 }

    /// Whether a move that begins there turns it. Beside it, it goes on to the next, or puts it away.
    func turns(from point: CGPoint) -> Bool {
        let side = min(bounds.width, bounds.height) * 0.8
        let own = CGRect(x: bounds.midX - side / 2, y: bounds.midY - side / 2, width: side, height: side)
        return isCloser || own.contains(point)
    }

    override func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
        guard gesture === turning else { return super.gestureRecognizerShouldBegin(gesture) }
        let (point, move) = (turning.location(in: self), turning.translation(in: self))
        return turns(from: CGPoint(x: point.x - move.x, y: point.y - move.y))
    }

    /// The moves of what it's in wait until it's clear that this isn't one for the model.
    func gestureRecognizer(
        _ gesture: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer
    ) -> Bool { gesture === turning && other is UIPanGestureRecognizer && other.view !== self }

    @objc private func turn(_ gesture: UIPanGestureRecognizer) {
        if gesture.state == .began {
            (began.around, began.above) = (model.around.simdEulerAngles.y, model.above.simdEulerAngles.x)
        }
        let move = gesture.translation(in: self)
        let step = Float.pi / Float(max(200, min(bounds.width, bounds.height)))
        model.around.simdEulerAngles.y = began.around - Float(move.x) * step
        model.above.simdEulerAngles.x = min(1.5, max(-1.5, began.above - Float(move.y) * step))
    }

    @objc private func comeCloser(_ gesture: UIPinchGestureRecognizer) {
        if gesture.state == .began { began.distance = model.eye.simdPosition.z }
        let distance = began.distance / Float(max(0.01, gesture.scale))
        model.eye.simdPosition.z = min(ModelScene.distance, max(ModelScene.distance * 0.3, distance))
        tellZoom()
    }

    @objc private func goBack() {
        SCNTransaction.begin()
        SCNTransaction.animationDuration = UIAccessibility.isReduceMotionEnabled ? 0 : 0.3
        model.reset()
        SCNTransaction.commit()
        tellZoom()
    }

    @objc private func tap() { onTap() }

    private func tellZoom() {
        guard wasCloser != isCloser else { return }
        wasCloser = isCloser
        onZoom(isCloser)
    }
}
