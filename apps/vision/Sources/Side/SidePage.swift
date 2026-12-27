import Observation
import SwiftUI
import WebKit

/// The web pages of the tabs that the app can't show itself. Each has its own, so
/// that what runs in one goes on while another shows.
@MainActor
final class SidePages {
    fileprivate(set) weak var shell: WebShell?
    private var pages: [String: SidePage] = [:]
    private var departures: [String: Task<Void, Never>] = [:]

    /// How long one is kept that nobody sees, and how many of them.
    private static let patience = Duration.seconds(300)
    private static let most = 4

    func attach(to shell: WebShell) { self.shell = shell }

    /// The page for a tab, or for choosing a new one.
    func page(for tab: SideTab?, in room: SideRoom) -> SidePage? {
        guard let shell else { return nil }
        let id = tab?.id ?? "new-tab"
        let key = "\(room.thread.threadID) \(id)"
        departures.removeValue(forKey: key)?.cancel()
        if let page = pages[key] {
            guard page.hasFailed else { return page }
            page.leave()
        }
        let page = SidePage(tab: tab, room: room, shell: shell)
        page.onTab = { [weak self, weak room] next in
            guard let self, let room, next != id else { return }
            // Here it would show the other one from now on.
            leave(page, key)
            Task { await room.follow(next) }
        }
        pages[key] = page
        page.load()
        return page
    }

    /// No view shows it any more.
    func hide(_ page: SidePage) {
        guard let key = pages.first(where: { $0.value === page })?.key else { return }
        page.park()
        departures[key]?.cancel()
        departures[key] = Task { [weak self] in
            // Not one that somebody talks with.
            repeat {
                guard (try? await Task.sleep(for: Self.patience)) != nil else { return }
            } while await page.isBusy
            if !Task.isCancelled { self?.close(key: key) }
        }
        Task { await self.limit(keeping: key) }
    }

    /// What it kept them in left the window.
    func leave(_ parking: UIView) {
        for page in pages.values where page.webView.superview === parking { page.park() }
    }

    /// The tab is gone.
    func close(_ id: SideTab.ID) {
        for key in pages.keys where key.hasSuffix(" \(id)") { close(key: key) }
    }

    private func close(key: String) {
        departures.removeValue(forKey: key)?.cancel()
        pages.removeValue(forKey: key)?.leave()
    }

    private func leave(_ page: SidePage, _ key: String) {
        Task {
            if await !page.isBusy, pages[key] === page { close(key: key) }
        }
    }

    private func limit(keeping kept: String) async {
        let hidden = departures.keys.filter { $0 != kept }
        for key in hidden.prefix(max(0, hidden.count + 1 - Self.most)) {
            if let page = pages[key], await !page.isBusy, departures[key] != nil { close(key: key) }
        }
    }
}

/// One tab as a web page: bb's, showing nothing but that, or one from elsewhere.
@MainActor
@Observable
final class SidePage: NSObject {
    enum Phase: Equatable {
        case loading, ready
        case failed(String)
    }

    private(set) var phase = Phase.loading
    @ObservationIgnored let webView: WKWebView
    /// The page is on another of its tabs.
    @ObservationIgnored fileprivate var onTab: ((SideTab.ID) -> Void)?
    @ObservationIgnored private weak var shell: WebShell?
    @ObservationIgnored private let address: URL?
    @ObservationIgnored private let thread: ThreadReference
    @ObservationIgnored private let isOutside: Bool
    @ObservationIgnored private var hasLoaded = false

    var hasFailed: Bool { if case .failed = phase { true } else { false } }

    fileprivate init(tab: SideTab?, room: SideRoom, shell: WebShell) {
        self.shell = shell
        thread = room.thread
        let server = shell.profile.serverURL
        if case .page(_, let url, _)? = tab?.content {
            address = url
            isOutside = url.map { !ServerAddress.isPage($0, of: server) } ?? true
        } else {
            address = ServerAddress.pageURL(server: server, path: room.thread.path)
            isOutside = false
        }
        let isPanel: Bool = if case .page? = tab?.content { false } else { true }
        let configuration = WKWebViewConfiguration()
        // Somebody else's page has no business with the server's cookies.
        configuration.websiteDataStore = isOutside ? .init(forIdentifier: Self.outside) : .default()
        configuration.allowsInlineMediaPlayback = true
        configuration.mediaTypesRequiringUserActionForPlayback = isPanel ? [] : .all
        let frame = CGRect(x: 0, y: 0, width: 320, height: 640)
        webView =
            isPanel
            ? PageWebView(frame: frame, configuration: configuration)
            : WKWebView(frame: frame, configuration: configuration)
        super.init()
        if isPanel {
            install(tab, room, shell)
            webView.registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) {
                [weak self] (_: WKWebView, _) in self?.applyScale()
            }
        }
        webView.navigationDelegate = self
        webView.uiDelegate = shell
        webView.allowsBackForwardNavigationGestures = !isPanel
        if isPanel {
            webView.isOpaque = false
            webView.backgroundColor = .clear
            webView.scrollView.backgroundColor = .clear
            webView.scrollView.bounces = false
            webView.scrollView.contentInsetAdjustmentBehavior = .never
        }
        #if os(visionOS)
            webView.overrideUserInterfaceStyle = .dark
        #endif
        #if DEBUG
            webView.isInspectable = true
        #endif
    }

    /// A store of its own that lasts, for those who sign in somewhere.
    private static let outside = UUID(uuidString: "6A7D8C2E-3B51-4E0F-9C44-0B1D5E7A2F63")!
    static let handlerName = "bbSide"

    private struct Seed: Encodable {
        let thread: String
        let tab: String?
        let tabs: [JSONValue]

        private enum Key: CodingKey { case thread, tab, tabs }
        func encode(to encoder: any Encoder) throws {
            var values = encoder.container(keyedBy: Key.self)
            try values.encode(thread, forKey: .thread)
            try values.encode(tab, forKey: .tab)
            try values.encode(tabs, forKey: .tabs)
        }
    }

    private func install(_ tab: SideTab?, _ room: SideRoom, _ shell: WebShell) {
        var tabs = room.tabs.all.map(\.json)
        if let tab, room.tabs[tab.id] == nil { tabs.append(tab.json) }
        let seed = Seed(thread: room.thread.threadID, tab: tab?.id, tabs: tabs)
        guard let json = try? JSONEncoder().encode(seed),
            let file = Bundle.main.url(forResource: "side", withExtension: "js"),
            let source = try? String(contentsOf: file, encoding: .utf8)
        else { return }
        let controller = webView.configuration.userContentController
        controller.add(Relay(page: self), name: Self.handlerName)
        for source in [
            shell.pageStyle.script,
            "\(source)\ninstallSide(\(String(decoding: json, as: UTF8.self)));",
        ] {
            controller.addUserScript(
                WKUserScript(
                    source: source, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        }
    }

    // MARK: - Its life

    fileprivate func load() {
        guard let address, let shell else { return phase = .failed("There’s nothing to show.") }
        phase = .loading
        Task {
            if !isOutside { await shell.model.session(for: shell.profile).prepare() }
            webView.load(URLRequest(url: address))
        }
    }

    func reload() { load() }

    /// Whether somebody talks with it, or listens.
    fileprivate var isBusy: Bool {
        get async {
            if webView.microphoneCaptureState == .active || webView.cameraCaptureState == .active {
                return true
            }
            return await webView.requestMediaPlaybackState() == .playing
        }
    }

    /// Keeps it in the window, unseen: outside of one WebKit cuts off a call.
    fileprivate func park() {
        webView.endEditing(true)
        guard let parking = shell?.parkings.allObjects.first(where: { $0.window != nil }) else {
            return
        }
        let size = webView.bounds.size
        webView.translatesAutoresizingMaskIntoConstraints = true
        webView.autoresizingMask = []
        parking.insertSubview(webView, at: 0)
        webView.frame = CGRect(origin: .zero, size: size)
        webView.isHidden = false
    }

    fileprivate func leave() {
        webView.stopLoading()
        webView.configuration.userContentController.removeAllScriptMessageHandlers()
        webView.removeFromSuperview()
        webView.loadHTMLString("", baseURL: nil)
    }

    private func receive(_ json: String) {
        struct Report: Decodable {
            let type: String
            let id, path: String?
        }
        guard let report = try? JSONDecoder().decode(Report.self, from: Data(json.utf8)) else {
            return
        }
        switch report.type {
        case "ready":
            applyScale()
            phase = .ready
        case "gone": phase = .failed("It isn’t there any more.")
        case "tab":
            if let id = report.id { onTab?(id) }
        case "keyboard":
            // For what a script focuses, as an editor does on a tap, WebKit
            // doesn't take it by itself.
            guard webView.becomeFirstResponder() else { return }
            webView.evaluateJavaScript("window.__bbVisionSide.refocus()")
        case "go":
            if let path = report.path { shell?.open(path) }
        default: break
        }
    }

    /// As large as the messages, and not larger once something in it is typed in.
    private func applyScale() {
        webView.evaluateJavaScript(
            PageStyle.scaleScript(PageStyle.scale(for: webView.traitCollection)))
    }

    private final class Relay: NSObject, WKScriptMessageHandler {
        weak var page: SidePage?
        init(page: SidePage) { self.page = page }
        func userContentController(
            _ controller: WKUserContentController, didReceive message: WKScriptMessage
        ) {
            guard message.frameInfo.isMainFrame, let json = message.body as? String else { return }
            page?.receive(json)
        }
    }
}

extension SidePage: WKNavigationDelegate {
    func webView(
        _ webView: WKWebView, decidePolicyFor action: WKNavigationAction
    ) async -> WKNavigationActionPolicy {
        guard let url = action.request.url else { return .cancel }
        if action.shouldPerformDownload { return .download }
        let isWeb = ["http", "https", "about", "blob", "data"].contains(url.scheme ?? "")
        if let target = action.targetFrame, !target.isMainFrame { return isWeb ? .allow : .cancel }
        if action.targetFrame == nil { return .allow }
        guard !isOutside, let server = shell?.profile.serverURL else { return isWeb ? .allow : .cancel }
        if url.scheme == "about" || ServerAddress.isPage(url, of: server) { return .allow }
        if ["http", "https", "mailto"].contains(url.scheme ?? "") {
            UIApplication.shared.open(url, options: [:], completionHandler: nil)
        }
        return .cancel
    }

    func webView(
        _ webView: WKWebView, decidePolicyFor response: WKNavigationResponse
    ) async -> WKNavigationResponsePolicy {
        guard response.isForMainFrame else { return .allow }
        if let http = response.response as? HTTPURLResponse, http.statusCode >= 500, !isOutside {
            phase = .failed("The server answered HTTP \(http.statusCode).")
            return .cancel
        }
        return response.canShowMIMEType ? .allow : .download
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        if webView.configuration.userContentController.userScripts.isEmpty { return phase = .ready }
        // One that never says so has something to show all the same.
        Task {
            try? await Task.sleep(for: .seconds(8))
            if phase == .loading { phase = .ready }
        }
    }

    func webView(
        _ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!,
        withError error: any Error
    ) {
        report(error)
    }

    func webView(
        _ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error
    ) {
        report(error)
    }

    private func report(_ error: any Error) {
        let error = error as NSError
        if error.domain == "WebKitErrorDomain" && error.code == 102 { return }
        if error.domain == NSURLErrorDomain && error.code == NSURLErrorCancelled { return }
        phase = .failed(error.localizedDescription)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { load() }

    func webView(
        _ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload
    ) { download.delegate = shell }

    func webView(
        _ webView: WKWebView, navigationResponse: WKNavigationResponse,
        didBecome download: WKDownload
    ) { download.delegate = shell }
}

/// Shows a tab's page where it stands, and gives it back after that.
struct SidePageView: View {
    let page: SidePage
    let onHide: () -> Void

    var body: some View {
        ZStack {
            Host(page: page, onHide: onHide)
                .opacity(page.phase == .ready ? 1 : 0)
                .ignoresSafeArea(.container, edges: .bottom)
            switch page.phase {
            case .ready: EmptyView()
            case .loading: ProgressView()
            case .failed(let detail):
                ContentUnavailableView {
                    Label("Can’t open this", systemImage: "wifi.exclamationmark")
                } description: {
                    Text(detail)
                } actions: {
                    Button("Try again") { page.reload() }
                }
            }
        }
        .accessibilityIdentifier("side-page")
    }

    private struct Host: UIViewRepresentable {
        let page: SidePage
        let onHide: () -> Void

        func makeCoordinator() -> Coordinator { Coordinator(onHide: onHide) }

        func makeUIView(context: Context) -> UIView {
            let view = UIView()
            let web = page.webView
            web.translatesAutoresizingMaskIntoConstraints = true
            web.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            web.frame = view.bounds
            view.addSubview(web)
            return view
        }

        func updateUIView(_ view: UIView, context: Context) {}

        static func dismantleUIView(_ view: UIView, coordinator: Coordinator) {
            // Another view may have it by now.
            if !view.subviews.isEmpty { coordinator.onHide() }
        }

        final class Coordinator {
            let onHide: () -> Void
            init(onHide: @escaping () -> Void) { self.onHide = onHide }
        }
    }
}
