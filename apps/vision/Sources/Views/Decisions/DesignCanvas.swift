import PaperKit
import PencilKit
import SwiftUI

/// What was drawn on a design.
struct DesignMarks: Sendable {
    /// All of it, to go over the design.
    let markup: PaperMarkup
    #if os(visionOS)
        /// The ink alone, to go on with.
        let drawing: PKDrawing
    #endif
}

/// What the bar over a design has the canvas do.
@MainActor
@Observable
final class DesignPen {
    /// What's on the design since drawing began; nil if nothing has changed.
    var marks: DesignMarks?
    private(set) var canUndo = false
    @ObservationIgnored weak var canvas: UIResponder?
    /// What ends it, for tools that have a button for that.
    @ObservationIgnored private(set) var finish: () -> Void = {}

    func begin(_ finish: @escaping () -> Void) {
        (marks, canUndo) = (nil, false)
        self.finish = finish
    }

    func undo() {
        canvas?.undoManager?.undo()
        look()
    }

    func look() { canUndo = canvas?.undoManager?.canUndo == true }
}

/// A design to look at closely, and to draw on with the system's own tools.
struct DesignCanvas: UIViewControllerRepresentable {
    let picture: UIImage
    /// What was drawn before.
    let marks: DesignMarks?
    let isDrawing: Bool
    let pen: DesignPen

    func makeUIViewController(context: Context) -> DesignEasel { DesignEasel(picture, marks, pen) }

    func updateUIViewController(_ easel: DesignEasel, context: Context) {
        easel.isDrawing = isDrawing
    }
}

extension CGSize {
    /// The size a design is drawn on at: the same longer side for each, for a line to be
    /// as wide.
    static func ofCanvas(for picture: UIImage) -> CGSize {
        let scale = 900 / max(picture.size.width, picture.size.height, 1)
        return CGSize(width: picture.size.width * scale, height: picture.size.height * scale)
    }
}
