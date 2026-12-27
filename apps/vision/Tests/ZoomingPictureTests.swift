import Testing
import UIKit

@testable import BBVision

@MainActor
struct ZoomingPictureTests {
    /// UIKit switches a scroll view's own pan on whenever it likes.
    @Test func looksAroundOnlyWhileClose() throws {
        let staged = try StagedWindow(size: CGSize(width: 400, height: 800))
        let view = ZoomingView()
        var told: [Bool] = []
        view.onZoom = { told.append($0) }
        view.frame = staged.window.bounds
        staged.window.addSubview(view)
        staged.window.isHidden = false
        let size = CGSize(width: 1200, height: 760)
        view.show(UIGraphicsImageRenderer(size: size).image { $0.fill(CGRect(origin: .zero, size: size)) })
        view.layoutIfNeeded()
        view.panGestureRecognizer.isEnabled = true
        #expect(!view.gestureRecognizerShouldBegin(view.panGestureRecognizer))

        view.setZoomScale(2, animated: false)
        #expect(told == [true])
        view.isInFront = false
        #expect(told == [true, false])
        #expect(!view.gestureRecognizerShouldBegin(view.panGestureRecognizer))
    }
}
