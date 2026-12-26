import PaperKit
import PencilKit
import UIKit

/// A design to look at closely, and to draw on with the system's own tools.
final class DesignEasel: UIViewController, @MainActor PaperMarkupViewController.Delegate {
    var isDrawing = false {
        didSet { if isDrawing != oldValue, isViewLoaded { takeUpTools() } }
    }
    private let pen: DesignPen
    fileprivate let paper: PaperMarkupViewController
    private let size: CGSize
    /// The room it was fitted into last.
    private var room = CGSize.zero
    #if targetEnvironment(macCatalyst)
        private let tools = MarkupToolbarViewController(supportedFeatureSet: .latest)
    #else
        private let tools = PKToolPicker()
    #endif

    init(_ picture: UIImage, _ marks: DesignMarks?, _ pen: DesignPen) {
        self.pen = pen
        size = .ofCanvas(for: picture)
        let bounds = CGRect(origin: .zero, size: size)
        paper = PaperMarkupViewController(
            markup: marks?.markup ?? PaperMarkup(bounds: bounds), supportedFeatureSet: .latest)
        super.init(nibName: nil, bundle: nil)
        let design = UIImageView(image: picture)
        design.frame = bounds
        paper.contentView = design
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("It's made in code.") }

    override func viewDidLoad() {
        super.viewDidLoad()
        paper.isEditable = false
        paper.delegate = self
        addChild(paper)
        paper.view.backgroundColor = .clear
        // Black ink stays black.
        paper.overrideUserInterfaceStyle = .light
        view.addSubview(paper.view)
        paper.didMove(toParent: self)
        #if targetEnvironment(macCatalyst)
            tools.delegate = self
            tools.indirectPointerTouchModes = [.selection, .drawing]
            addChild(tools)
            view.addSubview(tools.view)
            tools.didMove(toParent: self)
            tools.view.isHidden = true
        #else
            tools.colorUserInterfaceStyle = .light
            tools.addObserver(paper)
            tools.accessoryItem = UIBarButtonItem(
                systemItem: .add, primaryAction: UIAction { [weak self] in self?.offerMore($0) })
            paper.pencilKitResponderState.activeToolPicker = tools
            paper.pencilKitResponderState.toolPickerVisibility = .hidden
        #endif
        if isDrawing { takeUpTools() }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        var frame = view.bounds
        #if targetEnvironment(macCatalyst)
            if isDrawing {
                let height = tools.view.systemLayoutSizeFitting(frame.size).height
                (tools.view.frame, frame) = frame.divided(atDistance: max(height, 44), from: .minYEdge)
            }
        #endif
        paper.view.frame = frame
        guard frame.size != room, frame.width > 0, frame.height > 0 else { return }
        room = frame.size
        // It zooms within the room it knows of.
        paper.view.layoutIfNeeded()
        let fit = min(frame.width / size.width, frame.height / size.height)
        paper.zoomRange = fit...max(fit * 8, 4)
        paper.setContentVisibleFrame(CGRect(origin: .zero, size: size), animated: false)
    }

    private func takeUpTools() {
        paper.isEditable = isDrawing
        #if targetEnvironment(macCatalyst)
            tools.view.isHidden = !isDrawing
            tools.selectedIndirectPointerTouchMode = isDrawing ? .drawing : .selection
            paper.indirectPointerTouchMode = tools.selectedIndirectPointerTouchMode
            paper.drawingTool = tools.selectedDrawingTool
            view.setNeedsLayout()
        #else
            paper.directTouchMode = isDrawing ? .drawing : .selection
            paper.indirectPointerTouchMode = paper.directTouchMode
            paper.pencilKitResponderState.toolPickerVisibility = isDrawing ? .visible : .hidden
        #endif
        pen.canvas = isDrawing ? paper : nil
        if isDrawing { paper.becomeFirstResponder() } else { paper.resignFirstResponder() }
        pen.look()
    }

    #if !targetEnvironment(macCatalyst)
        /// Shapes, text and the like.
        private func offerMore(_ action: UIAction) {
            let menu = MarkupEditViewController(supportedFeatureSet: .latest)
            menu.delegate = paper
            menu.modalPresentationStyle = .popover
            menu.popoverPresentationController?.sourceItem =
                action.presentationSourceItem ?? tools.accessoryItem
            present(menu, animated: true)
        }
    #endif

    func paperMarkupViewControllerDidChangeMarkup(_ paper: PaperMarkupViewController) {
        guard isDrawing else { return }
        pen.marks = paper.markup.map(DesignMarks.init)
        pen.look()
    }
}

#if targetEnvironment(macCatalyst)
    /// The paper takes these from the menu a tool picker has, but not from the
    /// toolbar that stands in for one on a Mac.
    extension DesignEasel: @MainActor MarkupToolbarViewController.Delegate {
        private var menu: MarkupEditViewController { .init(supportedFeatureSet: .latest) }

        func markupToolbarViewController(
            _ toolbar: MarkupToolbarViewController, insertNewShape type: ShapeConfiguration.Shape
        ) { paper.markupEditViewController(menu, insertNewShape: type) }

        func markupToolbarViewControllerInsertNewTextbox(_ toolbar: MarkupToolbarViewController) {
            paper.markupEditViewControllerInsertNewTextbox(menu)
        }

        func markupToolbarViewController(
            _ toolbar: MarkupToolbarViewController, insertNewLineWithStartMarker start: Bool,
            endMarker end: Bool
        ) { paper.markupEditViewController(menu, insertNewLineWithStartMarker: start, endMarker: end) }

        func markupToolbarViewController(
            _ toolbar: MarkupToolbarViewController, insertNewContents contents: PaperMarkup
        ) { paper.markupEditViewController(menu, insertNewContents: contents) }

        func markupToolbarViewControllerSelectedIndirectPointerTouchModeChanged(
            _ toolbar: MarkupToolbarViewController
        ) { paper.indirectPointerTouchMode = toolbar.selectedIndirectPointerTouchMode }

        func markupToolbarViewControllerSelectedDrawingToolChanged(
            _ toolbar: MarkupToolbarViewController
        ) { paper.drawingTool = toolbar.selectedDrawingTool }
    }
#endif
