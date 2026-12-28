import SwiftUI
import WebKit

/// Runs a page an agent wrote, kept apart from everything else as bb's web app
/// does: in a frame without an origin, in a web view that knows no cookies, no
/// bridge and none of the app's scripts. All it can do is say how high it is,
/// and ask to follow a link the person tapped. It's as large as the device's text.
struct AgentPageFrame: UIViewRepresentable {
    /// The whole document, as `packages/vision-timeline` puts it together.
    let document: String
    /// The message that dresses it for light or dark, or "null" for one with a look
    /// of its own.
    let theme: String
    /// What's around it, if it's a file itself.
    var files: PageFiles?
    /// How high it is before it's made larger.
    var onHeight: (Double) -> Void = { _ in }
    /// The person put something into it.
    var onTouch: () -> Void = {}
    @Environment(\.openURL) private var openURL
    @Environment(\.dynamicTypeSize) private var typeSize

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> WKWebView {
        let coordinator = context.coordinator
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.allowsInlineMediaPlayback = true
        // The page's own scripts don't get to see this world.
        configuration.userContentController.add(
            coordinator, contentWorld: Self.world, name: Self.handlerName)
        if let source = Self.script {
            configuration.userContentController.addUserScript(
                WKUserScript(
                    source: source + "\ninstallAgentpage();", injectionTime: .atDocumentStart,
                    forMainFrameOnly: true, in: Self.world))
            configuration.userContentController.addUserScript(
                WKUserScript(
                    source: source + "\ninstallAgentpageInside();", injectionTime: .atDocumentStart,
                    forMainFrameOnly: false, in: Self.world))
        }
        if let files { configuration.setURLSchemeHandler(files, forURLScheme: PageFiles.scheme) }
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.navigationDelegate = coordinator
        view.uiDelegate = coordinator
        view.isOpaque = false
        view.backgroundColor = .clear
        view.scrollView.backgroundColor = .clear
        view.scrollView.contentInsetAdjustmentBehavior = .never
        // The conversation scrolls, or the page inside its frame.
        view.scrollView.isScrollEnabled = false
        #if DEBUG
            view.isInspectable = true
        #endif
        view.loadHTMLString(Self.around, baseURL: nil)
        return view
    }

    func updateUIView(_ view: WKWebView, context: Context) {
        let coordinator = context.coordinator
        (coordinator.onHeight, coordinator.onTouch) = (onHeight, onTouch)
        let schemes = ["http", "https"] + (files == nil ? [] : [PageFiles.scheme])
        coordinator.onLink = { if schemes.contains($0.scheme ?? "") { openURL($0) } }
        files?.document = document
        coordinator.address = files?.address?.absoluteString
        coordinator.show(document, theme, scale: PageStyle.scale(for: typeSize), in: view)
    }

    static func dismantleUIView(_ view: WKWebView, coordinator: Coordinator) {
        view.stopLoading()
        view.configuration.userContentController.removeAllScriptMessageHandlers()
    }

    fileprivate static let handlerName = "bbAgentPage"
    static let world = WKContentWorld.world(name: "bbAgentPage")

    private static let script = Bundle.main.url(forResource: "agentpage", withExtension: "js")
        .flatMap { try? String(contentsOf: $0, encoding: .utf8) }

    /// What the frame stands in.
    private static let around = """
        <!doctype html><html><head><meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <style>html,body{margin:0;height:100%;background:transparent;overflow:hidden}
        iframe{display:block;width:100%;height:100%;border:0;background:transparent}</style>
        </head><body></body></html>
        """

    @MainActor
    final class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate, WKUIDelegate {
        fileprivate var onHeight: (Double) -> Void = { _ in }
        fileprivate var onTouch: () -> Void = {}
        fileprivate var onLink: (URL) -> Void = { _ in }
        private var isLoaded = false
        private var document: String?
        private var theme: String?
        private var scale = 1.0
        /// Where the page is, if it's a file.
        fileprivate var address: String?
        private var shown: String?

        fileprivate func show(_ document: String, _ theme: String, scale: Double, in view: WKWebView) {
            let (isOther, isResized) = (theme != self.theme, scale != self.scale)
            (self.document, self.theme, self.scale) = (document, theme, scale)
            guard isLoaded else { return }
            if document != shown {
                shown = document
                call(
                    "show(html, JSON.parse(theme), scale, address)",
                    [
                        "html": address == nil ? document : "", "theme": theme, "scale": scale,
                        "address": address ?? NSNull(),
                    ], view)
                return
            }
            if isOther { call("dress(JSON.parse(theme))", ["theme": theme], view) }
            if isResized { call("resize(scale)", ["scale": scale], view) }
        }

        private func call(_ function: String, _ values: [String: Any], _ view: WKWebView) {
            view.callAsyncJavaScript(
                "window.__bbVisionAgentPage.\(function)", arguments: values, in: nil,
                in: AgentPageFrame.world)
        }

        func webView(_ view: WKWebView, didFinish navigation: WKNavigation!) {
            isLoaded = true
            if let document, let theme { show(document, theme, scale: scale, in: view) }
        }

        func webViewWebContentProcessDidTerminate(_ view: WKWebView) {
            isLoaded = false
            shown = nil
            view.loadHTMLString(AgentPageFrame.around, baseURL: nil)
        }

        /// Only the frame inside may go anywhere.
        func webView(
            _ view: WKWebView, decidePolicyFor action: WKNavigationAction
        ) async -> WKNavigationActionPolicy {
            if action.shouldPerformDownload { return .cancel }
            guard let frame = action.targetFrame else { return .cancel }
            return frame.isMainFrame && isLoaded ? .cancel : .allow
        }

        func webView(
            _ view: WKWebView, decideMediaCapturePermissionsFor origin: WKSecurityOrigin,
            initiatedBy frame: WKFrameInfo, type: WKMediaCaptureType
        ) async -> WKPermissionDecision { .deny }

        func userContentController(
            _ controller: WKUserContentController, didReceive message: WKScriptMessage
        ) {
            struct Report: Decodable {
                let type: String
                let height: Double?
                let url: URL?
            }
            guard let json = message.body as? String,
                let report = try? JSONDecoder().decode(Report.self, from: Data(json.utf8))
            else { return }
            guard message.frameInfo.isMainFrame else {
                if report.type == "touched" { onTouch() }
                return
            }
            switch report.type {
            case "height": if let height = report.height { onHeight(height) }
            case "link": if let url = report.url { onLink(url) }
            default: break
            }
        }
    }
}
