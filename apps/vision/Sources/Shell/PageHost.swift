import UIKit

/// The web view of a page. Where the app shows a thread itself, the page is only
/// there for what lies over that.
///
/// It holds the web view rather than being it: the shell outlives any one view
/// of its page, and an old one going away mustn't take the page along.
final class PageHost: UIView {
    private var shell: WebShell?
    private var cameToWindow = ContinuousClock.now

    override func didMoveToWindow() {
        super.didMoveToWindow()
        cameToWindow = .now
        guard let shell else { return }
        if window != nil {
            hold(shell)
        } else if shell.webView.superview === self {
            letGo(of: shell)
        }
    }

    /// On the way back to a thread, the view of the one that goes may take the page
    /// from the one that comes, which is in the window by then and isn't told again.
    private func letGo(of shell: WebShell) {
        let next = shell.hosts.allObjects.filter { $0.window != nil && $0.shell === shell }
            .max { $0.cameToWindow < $1.cameToWindow }
        if let next { next.hold(shell) } else { shell.park() }
    }

    /// What's meant for the app's own goes through to it.
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        guard super.point(inside: point, with: event), let shell else { return false }
        let isBehind = shell.showsThread && shell.conversation.current != nil
        guard isBehind || shell.beginsThread else { return true }
        return shell.covers.contains { $0.contains(point) }
    }

    /// Takes the page once it's in a window itself: out of one, WebKit would cut
    /// off a voice call.
    func hold(_ shell: WebShell) {
        self.shell = shell
        shell.hosts.add(self)
        guard window != nil, shell.webView.superview !== self else { return }
        subviews.forEach { $0.removeFromSuperview() }
        let page = shell.webView
        page.translatesAutoresizingMaskIntoConstraints = true
        page.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        page.frame = bounds
        addSubview(page)
    }
}
