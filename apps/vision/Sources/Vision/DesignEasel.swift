import PaperKit
import PencilKit
import UIKit

/// A design to look at closely, and to draw on with the system's own tools. The paper
/// that other devices have takes a stylus alone here; this takes a pinch as well.
final class DesignEasel: UIViewController, PKCanvasViewDelegate, PKToolPicker.Delegate {
    var isDrawing = false {
        didSet { if isDrawing != oldValue, isViewLoaded { takeUpTools() } }
    }
    private let pen: DesignPen
    private let size: CGSize
    private let design: UIImageView
    private let canvas = PKCanvasView()
    private let tools = PKToolPicker()
    /// The room it was fitted into last.
    private var room = CGSize.zero

    init(_ picture: UIImage, _ marks: DesignMarks?, _ pen: DesignPen) {
        self.pen = pen
        size = .ofCanvas(for: picture)
        design = UIImageView(image: picture)
        if let marks { canvas.drawing = marks.drawing }
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("It's made in code.") }

    override func viewDidLoad() {
        super.viewDidLoad()
        canvas.delegate = self
        canvas.drawingPolicy = .anyInput
        canvas.isDrawingEnabled = false
        canvas.contentInsetAdjustmentBehavior = .never
        canvas.backgroundColor = .clear
        canvas.isOpaque = false
        // Black ink stays black.
        canvas.overrideUserInterfaceStyle = .light
        tools.colorUserInterfaceStyle = .light
        canvas.insertSubview(design, at: 0)
        view.addSubview(canvas)
        tools.addObserver(canvas)
        tools.delegate = self
        if isDrawing { takeUpTools() }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        canvas.frame = view.bounds
        guard view.bounds.size != room, view.bounds.width > 0, view.bounds.height > 0 else { return }
        room = view.bounds.size
        let fit = min(room.width / size.width, room.height / size.height)
        canvas.minimumZoomScale = fit
        canvas.maximumZoomScale = max(fit * 8, 4)
        canvas.zoomScale = fit
        place()
    }

    /// Has the design where its drawing is, in the middle of what room is left.
    private func place() {
        let scale = canvas.zoomScale
        canvas.contentSize = CGSize(width: size.width * scale, height: size.height * scale)
        design.frame = CGRect(origin: .zero, size: canvas.contentSize)
        let (beside, above) = (
            max(0, room.width - design.frame.width) / 2, max(0, room.height - design.frame.height) / 2
        )
        canvas.contentInset = UIEdgeInsets(top: above, left: beside, bottom: above, right: beside)
    }

    private func takeUpTools() {
        canvas.isDrawingEnabled = isDrawing
        pen.canvas = isDrawing ? canvas : nil
        tools.setVisible(isDrawing, forFirstResponder: canvas)
        if isDrawing { canvas.becomeFirstResponder() } else { canvas.resignFirstResponder() }
        pen.look()
    }

    func scrollViewDidZoom(_ scrollView: UIScrollView) { place() }

    func canvasViewDrawingDidChange(_ canvas: PKCanvasView) {
        guard isDrawing else { return }
        var markup = PaperMarkup(bounds: CGRect(origin: .zero, size: size))
        markup.append(contentsOf: canvas.drawing)
        pen.marks = DesignMarks(markup: markup, drawing: canvas.drawing)
        pen.look()
    }

    func toolPickerWillDismiss(_ tools: PKToolPicker) -> Bool {
        pen.finish()
        return true
    }
}
