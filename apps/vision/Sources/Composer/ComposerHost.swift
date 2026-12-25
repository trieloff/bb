import SwiftUI
import UIKit

/// The web view of a page, with the app's message box over the page's own.
///
/// It holds the web view rather than being it: the shell outlives any one view
/// of its page, and an old one going away mustn't take the page along.
final class ComposerHost: UIView {
    private var shell: WebShell?
    private var box: UIView?
    private var suggestions: UIView?
    private var suggestionsPlace: SuggestionsPlace?
    private var pageBottom: NSLayoutConstraint?
    private var keyboardTop: NSLayoutConstraint?
    private var place: Place?
    private var cameToWindow = ContinuousClock.now

    /// Where the box is in the page. It keeps to the nearer edge, so that it
    /// stays put there while the page makes room for more lines or a keyboard.
    private struct Place {
        let left, width, height, top, bottom: NSLayoutConstraint
    }

    private struct SuggestionsPlace {
        let above, below, height: NSLayoutConstraint
    }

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

    /// The app's messages lie behind the page, or in front of it, and get what's
    /// meant for them.
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        guard super.point(inside: point, with: event), let shell else { return false }
        let isOurs = [box, suggestions].contains {
            $0.map { !$0.isHidden && $0.isUserInteractionEnabled && $0.frame.contains(point) }
                ?? false
        }
        if isOurs { return true }
        return !shell.conversation.takes(point)
    }

    /// Takes the page once it's in a window itself: out of one, WebKit would cut
    /// off a voice call.
    func hold(_ shell: WebShell) {
        self.shell = shell
        shell.hosts.add(self)
        guard window != nil, shell.webView.superview !== self else { return }
        subviews.forEach { $0.removeFromSuperview() }
        let page = shell.webView
        page.frame = bounds
        page.translatesAutoresizingMaskIntoConstraints = false
        addSubview(page)
        let pageBottom = page.bottomAnchor.constraint(equalTo: bottomAnchor)
        // Only a keyboard may move it, not what lies over the page. The guide
        // follows the keyboard with a priority of 999, so this stays below.
        pageBottom.priority = .init(998)
        NSLayoutConstraint.activate([
            page.topAnchor.constraint(equalTo: topAnchor),
            page.leadingAnchor.constraint(equalTo: leadingAnchor),
            page.trailingAnchor.constraint(equalTo: trailingAnchor),
            page.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor),
            pageBottom,
        ])
        addBox(for: shell, over: page)
        setNeedsUpdateProperties()
    }

    /// Has the page end above the keyboard. The web view only makes room for one of
    /// its own.
    private func makeRoomForKeyboard(_ isWriting: Bool) {
        #if os(iOS)
            guard isWriting != (keyboardTop?.isActive ?? false) else { return }
            keyboardTop?.isActive = false
            keyboardTop = nil
            guard isWriting, let shell, let window else { return }
            // Only the window's own view always knows where the keyboard is. Views
            // further in no longer do once SwiftUI has moved what's around them.
            let root = window.rootViewController?.view
            let guide = (root.flatMap { isDescendant(of: $0) ? $0 : nil } ?? self).keyboardLayoutGuide
            guide.usesBottomSafeArea = false
            keyboardTop = shell.webView.bottomAnchor.constraint(lessThanOrEqualTo: guide.topAnchor)
            keyboardTop?.isActive = true
        #endif
    }

    private func addBox(for shell: WebShell, over page: UIView) {
        // Its place is the page's to say, whatever the screen's edges take.
        let box = UIHostingConfiguration { ComposerArea(shell: shell).ignoresSafeArea() }
            .margins(.all, 0)
            .makeContentView()
        box.translatesAutoresizingMaskIntoConstraints = false
        box.backgroundColor = .clear
        box.isHidden = true
        addSubview(box)
        let place = Place(
            left: box.leftAnchor.constraint(equalTo: page.leftAnchor),
            width: box.widthAnchor.constraint(equalToConstant: 300),
            height: box.heightAnchor.constraint(equalToConstant: 50),
            top: box.topAnchor.constraint(equalTo: page.topAnchor),
            bottom: box.bottomAnchor.constraint(equalTo: page.bottomAnchor))
        NSLayoutConstraint.activate([place.left, place.width, place.height, place.bottom])
        self.box = box
        self.place = place
        addSuggestions(for: shell, beside: box)
    }

    private func addSuggestions(for shell: WebShell, beside box: UIView) {
        let list = UIHostingConfiguration {
            SuggestionList(composer: shell.composer).ignoresSafeArea()
        }
        .margins(.all, 0)
        .makeContentView()
        list.translatesAutoresizingMaskIntoConstraints = false
        list.backgroundColor = .clear
        list.isHidden = true
        addSubview(list)
        let height = list.heightAnchor.constraint(equalToConstant: 0)
        height.priority = .defaultHigh
        let limits = [
            list.topAnchor.constraint(
                greaterThanOrEqualTo: safeAreaLayoutGuide.topAnchor, constant: 8),
            list.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor, constant: -8),
        ]
        // The page says where the box is before it knows its own size, and with
        // the box beyond the edge, the page would have to give way.
        for limit in limits { limit.priority = .init(900) }
        let place = SuggestionsPlace(
            above: list.bottomAnchor.constraint(equalTo: box.topAnchor),
            below: list.topAnchor.constraint(equalTo: box.bottomAnchor, constant: 8),
            height: height)
        NSLayoutConstraint.activate(
            limits + [
                list.leadingAnchor.constraint(equalTo: box.leadingAnchor),
                list.trailingAnchor.constraint(equalTo: box.trailingAnchor),
                place.above, height,
            ])
        suggestions = list
        suggestionsPlace = place
    }

    private func placeSuggestions() {
        guard let shell, let suggestions, let suggestionsPlace else { return }
        let content = shell.phase == .ready ? shell.composer.suggestions : nil
        suggestions.isHidden = content == nil
        guard let content else { return }
        suggestionsPlace.height.constant = shell.composer.suggestionsHeight
        // Above the box itself, whatever stands on it.
        suggestionsPlace.above.constant = shell.composer.lead - 8
        let isBelow = content.isBelow && !shell.composer.isBroughtDown
        (isBelow ? suggestionsPlace.above : suggestionsPlace.below).isActive = false
        (isBelow ? suggestionsPlace.below : suggestionsPlace.above).isActive = true
    }

    /// UIKit calls this again when something it read of the shell changes.
    override func updateProperties() {
        super.updateProperties()
        // Once the page is elsewhere, nothing here can be tied to it.
        guard let shell, shell.webView.superview === self, let box, let place else { return }
        makeRoomForKeyboard(
            shell.composer.isEditing || shell.inbox.unfolds && shell.inbox.isWriting)
        placeSuggestions()
        guard let state = shell.composer.state, shell.phase == .ready else {
            box.isHidden = true
            return
        }
        let scale = shell.webView.scrollView.zoomScale
        let isBroughtDown = shell.composer.isBroughtDown
        let below = state.frame.viewport - state.frame.y - state.frame.height
        // While the page still has to make room for the keyboard, its box is behind it.
        let isAtEnd = isBroughtDown || shell.composer.isEditing && below < 0
        let isLow = isAtEnd || below < state.frame.y
        if let column = shell.conversation.column, shell.inbox.unfolds {
            place.left.constant = column.minX
            place.width.constant = column.width
        } else {
            place.left.constant = state.frame.x * scale
            place.width.constant = state.frame.width * scale
        }
        if shell.composer.height > 0 { place.height.constant = shell.composer.height }
        place.top.constant = state.frame.y * scale
        place.bottom.constant = isAtEnd ? -PageComposer.margin - edge : -below * scale
        // The one that goes comes first: they'd contradict each other.
        (isLow ? place.top : place.bottom).isActive = false
        (isLow ? place.bottom : place.top).isActive = true
        box.isHidden = false
        box.isUserInteractionEnabled = !state.isCovered
        let alpha = state.isCovered ? 0.0 : 1
        if box.alpha != alpha { UIView.animate(withDuration: 0.15) { box.alpha = alpha } }
    }

    /// What the screen's edge takes from the page, unless a keyboard is there.
    private var edge: Double {
        guard let shell, shell.webView.frame.maxY >= bounds.maxY - 1 else { return 0 }
        return safeAreaInsets.bottom
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        // Its box may be tied to the end of the page.
        if shell?.composer.isBroughtDown == true { setNeedsUpdateProperties() }
        guard let shell else { return }
        let room = shell.webView.bounds.height
        if shell.composer.room != room { shell.composer.room = room }
    }
}
