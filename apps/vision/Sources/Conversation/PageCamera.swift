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

    /// What a post shows besides its words.
    struct PostShot: Sendable {
        let photo: UIImage
        let face: UIImage?
        /// Whether it's the still of one.
        let isVideo: Bool
    }

    #if DEBUG
        /// What stands in for all other servers in the UI tests.
        static var standIn: URL?
    #endif

    /// As wide as a page needs for its usual look, and as high as a card shows of it.
    private static let size = CGSize(width: 780, height: 780 * LinkCard.pictureShape)
    private static let limit = Duration.seconds(12)
    /// As wide as X makes one at most, and high enough for a tall photo below its words.
    private static let postSize = CGSize(width: 550, height: 1200)

    private var last: Task<Void, Never>?

    func shoot(_ url: URL, width: Double) async -> Shot? {
        await inTurn { await self.take(url, width: width) }
    }

    /// The photo of a post on X, from the page X has for showing it elsewhere.
    func shootPost(_ url: URL) async -> PostShot? {
        await inTurn {
            let isDark = Self.window?.traitCollection.userInterfaceStyle == .dark
            guard let page = Self.embed(of: url, isDark: isDark) else { return nil }
            return await self.open(page, size: Self.postSize) { await Self.postShot(of: $0) }
        }
    }

    nonisolated static func embed(of url: URL, isDark: Bool = false) -> URL? {
        guard let id = url.path().firstMatch(of: /\/status(?:es)?\/(\d+)/)?.1 else { return nil }
        let theme = isDark ? "dark" : "light"
        let page = "https://platform.twitter.com/embed/Tweet.html"
        return URL(string: "\(page)?id=\(id)&dnt=true&hideThread=true&theme=\(theme)")
    }

    private func inTurn<Result: Sendable>(_ work: @escaping @MainActor () async -> Result?) async -> Result? {
        let before = last
        let task = Task { () -> Result? in
            await before?.value
            return Task.isCancelled ? nil : await work()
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

    private static var window: UIWindow? {
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }?.keyWindow
    }

    private func open<Result>(_ url: URL, size: CGSize, _ look: (WKWebView) async -> Result?) async -> Result? {
        guard let window = Self.window else { return nil }
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.allowsInlineMediaPlayback = true
        configuration.mediaTypesRequiringUserActionForPlayback = .all
        let view = WKWebView(frame: .init(origin: .zero, size: size), configuration: configuration)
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
        return await look(view)
    }

    private func take(_ url: URL, width: Double) async -> Shot? {
        await open(url, size: Self.size) { view in
            guard await Self.isWorthShowing(view),
                let image = await Self.image(of: view, width: width), !Self.isBlank(image)
            else { return nil }
            return Shot(image: image, title: view.title.flatMap { $0.isEmpty ? nil : $0 })
        }
    }

    private static func image(of view: WKWebView, width: Double) async -> UIImage? {
        #if !os(visionOS)
            // It would blur what's at the top.
            view.scrollView.topEdgeEffect.isHidden = true
        #endif
        let snapshot = WKSnapshotConfiguration()
        snapshot.rect = view.bounds
        snapshot.snapshotWidth = NSNumber(value: width)
        return try? await view.takeSnapshot(configuration: snapshot)
    }

    /// Where a post has its photo, and the picture of who wrote it.
    private struct PostLook: Decodable, Equatable, Sendable {
        let photo: [Double]
        let face: [Double]?
        let isVideo: Bool
        /// How wide the page is in its own measure.
        let width: Double
        /// Whether the face is still on its way.
        let isWaiting: Bool

        /// Cuts one out of a picture of the page, without the line around it.
        func part(_ frame: [Double], of page: UIImage) -> UIImage? {
            guard frame.count == 4, width > 0, let pixels = page.cgImage else { return nil }
            let scale = Double(pixels.width) / width
            let part = CGRect(x: frame[0], y: frame[1], width: frame[2], height: frame[3])
                .insetBy(dx: 1, dy: 1).applying(.init(scaleX: scale, y: scale)).integral
                .intersection(CGRect(x: 0, y: 0, width: pixels.width, height: pixels.height))
            guard part.width >= 20 * scale, part.height >= 20 * scale else { return nil }
            guard let cut = pixels.cropping(to: part) else { return nil }
            // Drawn anew, or it keeps all of the page.
            let size = CGSize(width: part.width / page.scale, height: part.height / page.scale)
            let format = UIGraphicsImageRendererFormat()
            (format.scale, format.opaque) = (page.scale, true)
            return UIGraphicsImageRenderer(size: size, format: format).image { _ in
                UIImage(cgImage: cut).draw(in: CGRect(origin: .zero, size: size))
            }
        }
    }

    /// Waits for both to be there, and to stay where they are. One that's gone, or that X
    /// doesn't show to everyone, has none.
    static func postShot(
        of view: WKWebView, atMost limit: Duration = .seconds(15)
    ) async -> PostShot? {
        let end = ContinuousClock.now + limit
        var last: PostLook?
        while .now < end {
            let look = await ask(postScript, view, PostLook.self)
            // Without the face rather than without the photo.
            let isReady = look?.isWaiting == false || .now + .seconds(1) > end
            if let look, look == last, isReady, let page = await image(of: view, width: view.bounds.width),
                // It may have moved meanwhile.
                await ask(postScript, view, PostLook.self) == look
            {
                guard let photo = look.part(look.photo, of: page), !isBlank(photo) else { return nil }
                let face = look.face.flatMap { look.part($0, of: page) }
                return PostShot(photo: photo, face: face, isVideo: look.isVideo)
            }
            last = look
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return nil }
        }
        return nil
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

    private static let pageScript = script("pagelook", "lookAtPage")
    private static let postScript = script("postlook", "lookAtPost")

    private static func script(_ name: String, _ function: String) -> String? {
        Bundle.main.url(forResource: name, withExtension: "js")
            .flatMap { try? String(contentsOf: $0, encoding: .utf8) }
            .map { "\($0)\n\(function)();" }
    }

    private static func ask<Answer: Decodable>(
        _ script: String?, _ view: WKWebView, _ type: Answer.Type
    ) async -> Answer? {
        guard let script,
            let answer = try? await view.evaluateJavaScript(script, in: nil, contentWorld: .defaultClient),
            let json = answer as? String
        else { return nil }
        return try? JSONDecoder().decode(Answer.self, from: Data(json.utf8))
    }

    static func look(at view: WKWebView) async -> Look? { await ask(pageScript, view, Look.self) }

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
                    .appending(queryItems: URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? [])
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
