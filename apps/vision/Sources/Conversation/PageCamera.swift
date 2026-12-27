import UIKit
import WebKit

/// Takes pictures of pages that bring none of their own. It opens them out of sight,
/// one after the other, in a browser that knows nothing of the person.
@MainActor
final class PageCamera {
    struct Shot: Sendable {
        let image: UIImage
        let title: String?
    }

    #if DEBUG
        /// What stands in for all other servers in the UI tests.
        static var standIn: URL?
    #endif

    /// As wide as a page needs for its usual look, and as high as a card shows of it.
    private static let size = CGSize(width: 780, height: 780 * LinkCard.pictureShape)
    private static let limit = Duration.seconds(12)

    private var last: Task<Void, Never>?

    func shoot(_ url: URL, width: Double) async -> Shot? {
        let before = last
        let task = Task { () -> Shot? in
            await before?.value
            return Task.isCancelled ? nil : await take(url, width: width)
        }
        last = Task { _ = await task.value }
        return await withTaskCancellationHandler { await task.value } onCancel: { task.cancel() }
    }

    /// Opening a page can use up an address that's only good once.
    nonisolated static func mayOpen(_ url: URL) -> Bool {
        guard LinkPreviews.isPublic(url) else { return false }
        let names = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.map(\.name) ?? []
        let isOnce = /token|secret|signature|password|invite|ticket|^(?:code|key|sig|auth|otp)$/.ignoresCase()
        return !names.contains { $0.contains(isOnce) }
    }

    private func take(_ url: URL, width: Double) async -> Shot? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let window = scenes.first(where: { $0.activationState == .foregroundActive })?.keyWindow
        else { return nil }
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.allowsInlineMediaPlayback = true
        configuration.mediaTypesRequiringUserActionForPlayback = .all
        let view = WKWebView(frame: .init(origin: .zero, size: Self.size), configuration: configuration)
        view.scrollView.contentInsetAdjustmentBehavior = .never
        // A page is only drawn in a window.
        let dark = UIView()
        dark.clipsToBounds = true
        dark.isUserInteractionEnabled = false
        dark.accessibilityElementsHidden = true
        dark.addSubview(view)
        window.insertSubview(dark, at: 0)
        defer {
            view.stopLoading()
            dark.removeFromSuperview()
        }
        let visit = Visit()
        view.navigationDelegate = visit
        guard await visit.go(to: url, in: view, atMost: Self.limit) else { return nil }
        guard await Self.isWorthShowing(view) else { return nil }
        let snapshot = WKSnapshotConfiguration()
        snapshot.rect = view.bounds
        snapshot.snapshotWidth = NSNumber(value: width)
        guard let image = try? await view.takeSnapshot(configuration: snapshot), !Self.isBlank(image)
        else { return nil }
        return Shot(image: image, title: view.title.flatMap { $0.isEmpty ? nil : $0 })
    }

    /// What there is to see of a page right now.
    struct Look: Decodable, Equatable, Sendable {
        /// Whether something in view is still on its way.
        let isLoading: Bool
        /// Whether it asks to sign in, for consent, or for proof of being human.
        let isWall: Bool
        /// Whether there's next to nothing on it.
        let isPoor: Bool
        /// Differs as long as it changes.
        let mark: String

        var isGood: Bool { !isLoading && !isWall && !isPoor }
    }

    private static let script = Bundle.main.url(forResource: "pagelook", withExtension: "js")
        .flatMap { try? String(contentsOf: $0, encoding: .utf8) }
        .map { $0 + "\nlookAtPage();" }

    static func look(at view: WKWebView) async -> Look? {
        guard let script,
            let answer = try? await view.evaluateJavaScript(script, in: nil, contentWorld: .defaultClient),
            let json = answer as? String
        else { return nil }
        return try? JSONDecoder().decode(Look.self, from: Data(json.utf8))
    }

    /// Waits until nothing on it changes any more. No picture is better than one of a page
    /// that's still coming, or that shows a wall.
    static func isWorthShowing(_ view: WKWebView, atMost limit: Duration = .seconds(8)) async -> Bool {
        let end = ContinuousClock.now + limit
        var last: Look?
        var same = 0
        while .now < end {
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return false }
            let look = await look(at: view)
            same = look != nil && look == last ? same + 1 : 0
            last = look
            guard let look else { continue }
            if look.isGood, same >= 2 { return true }
            // One that's still empty may fill up. A wall stays.
            if look.isWall, !look.isLoading, same >= 5 { return false }
        }
        return false
    }

    static func isBlank(_ image: UIImage) -> Bool {
        let side = 24
        guard let picture = image.cgImage,
            let context = CGContext(
                data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
        else { return true }
        context.draw(picture, in: CGRect(x: 0, y: 0, width: side, height: side))
        guard let data = context.data else { return true }
        let shades = UnsafeRawBufferPointer(start: data, count: side * side)
        return Int(shades.max() ?? 0) - Int(shades.min() ?? 0) < 6
    }
}

/// One page on its way.
@MainActor
private final class Visit: NSObject, WKNavigationDelegate {
    private var whenOver: CheckedContinuation<Bool, Never>?
    private var isThere = false

    func go(to url: URL, in view: WKWebView, atMost limit: Duration) async -> Bool {
        var request = URLRequest(url: address(of: url))
        request.allowsConstrainedNetworkAccess = false
        let end = Task {
            try await Task.sleep(for: limit)
            // A page may go on loading for ever.
            finish(isThere)
        }
        defer { end.cancel() }
        return await withCheckedContinuation {
            whenOver = $0
            view.load(request)
        }
    }

    private func finish(_ isGood: Bool) {
        whenOver?.resume(returning: isGood)
        whenOver = nil
    }

    private func address(of url: URL) -> URL {
        #if DEBUG
            if let server = PageCamera.standIn, let host = url.host() {
                return server.appending(path: "stand-in/pages/\(host)\(url.path())")
            }
        #endif
        return url
    }

    private func mayGo(to url: URL?) -> Bool {
        guard let url, ["http", "https"].contains(url.scheme?.lowercased()) else { return false }
        #if DEBUG
            if let server = PageCamera.standIn { return url.host() == server.host() }
        #endif
        return LinkPreviews.isPublic(url)
    }

    func webView(_ view: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard let frame = action.targetFrame, !action.shouldPerformDownload else { return .cancel }
        if !frame.isMainFrame || mayGo(to: action.request.url) { return .allow }
        if !isThere { finish(false) }
        return .cancel
    }

    func webView(
        _ view: WKWebView, decidePolicyFor response: WKNavigationResponse
    ) async -> WKNavigationResponsePolicy {
        guard response.isForMainFrame else { return response.canShowMIMEType ? .allow : .cancel }
        let status = (response.response as? HTTPURLResponse)?.statusCode ?? 0
        let isPage = ["text/html", "application/xhtml+xml"].contains(response.response.mimeType)
        if isPage, (200..<300).contains(status) { return .allow }
        finish(false)
        return .cancel
    }

    func webView(_ view: WKWebView, didCommit navigation: WKNavigation!) { isThere = true }

    func webView(_ view: WKWebView, didFinish navigation: WKNavigation!) { finish(true) }

    func webView(_ view: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) {
        fail(error)
    }

    func webView(
        _ view: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error
    ) {
        fail(error)
    }

    /// One that leads on to another gives up the first.
    private func fail(_ error: any Error) {
        if (error as? URLError)?.code != .cancelled { finish(false) }
    }

    func webViewWebContentProcessDidTerminate(_ view: WKWebView) { finish(false) }
}
