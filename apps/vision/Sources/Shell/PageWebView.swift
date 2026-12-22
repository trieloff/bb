import UIKit
import WebKit

/// The page's web view, with the insets its layout keeps clear decided here.
final class PageWebView: WKWebView {
    /// Bars down the side of the window already clear its top, though the
    /// system still reports a top bar's height there.
    var isTopClear = false {
        didSet { if isTopClear != oldValue { insetsChanged() } }
    }
    var onInsetsChange: ((UIEdgeInsets) -> Void)?

    override var safeAreaInsets: UIEdgeInsets {
        var insets = super.safeAreaInsets
        if isTopClear { insets.top = 0 }
        return insets
    }

    override func safeAreaInsetsDidChange() {
        super.safeAreaInsetsDidChange()
        onInsetsChange?(safeAreaInsets)
    }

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
