import UIKit
import WebKit

/// The page's web view, with the insets its layout keeps clear decided here.
final class PageWebView: WKWebView {
    /// What lies over the top of the page where the system's bars run down the side
    /// of the window. It still reports a top bar's height there.
    var titleHeight: Double? {
        didSet { if titleHeight != oldValue { insetsChanged() } }
    }
    var onInsetsChange: ((UIEdgeInsets) -> Void)?

    override var safeAreaInsets: UIEdgeInsets {
        var insets = super.safeAreaInsets
        if let titleHeight { insets.top = titleHeight }
        return insets
    }

    override func safeAreaInsetsDidChange() {
        super.safeAreaInsetsDidChange()
        onInsetsChange?(safeAreaInsets)
    }

    /// Since when the app's own message box has the keyboard, if it does.
    ///
    /// The page has its box focused meanwhile, for which WebKit takes the
    /// keyboard where it thinks there's a real one, as on Apple Vision Pro. Only
    /// a touch in the page since then may have it.
    var keyboardTaken: (() -> ContinuousClock.Instant?)?
    private(set) var lastTouch = ContinuousClock.now - .seconds(60)

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let view = super.hitTest(point, with: event)
        if view != nil, event?.type == .touches { lastTouch = .now }
        return view
    }

    override func becomeFirstResponder() -> Bool {
        if let taken = keyboardTaken?(), lastTouch < taken || .now - lastTouch > .seconds(1) {
            return false
        }
        return super.becomeFirstResponder()
    }

    /// Gives the page the keyboard, whoever has it.
    func takeKeyboard() -> Bool { super.becomeFirstResponder() }

    private func insetsChanged() {
        safeAreaInsetsDidChange()
        setNeedsLayout()
    }

    #if !os(visionOS)
        /// The page has controls of its own for what the system's bar over the
        /// keyboard offers, and the bar takes room from the conversation.
        override var inputAccessoryView: UIView? { nil }
    #endif
}
