import Foundation
import Testing
import WebKit

@testable import BBVision

/// A real web view with some of the app's page scripts, and what they report.
@MainActor
final class ScriptedPage: NSObject, WKScriptMessageHandler {
    struct TimedOut: Error {}

    private(set) var messages: [PageMessage] = []
    let webView: WKWebView

    /// `scripts` are names of files, each with a function to install it, and
    /// what that takes, if anything: "conversation(true)". They find
    /// the bridge's `window.bb.native` there, as in the app, and what `earlier`
    /// does.
    init(_ html: String, earlier: String = "", scripts: String...) async throws {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        webView = WKWebView(
            frame: CGRect(x: 0, y: 0, width: 400, height: 600), configuration: configuration)
        super.init()
        var sources = ["window.bb = { native: {} };", earlier]
        for script in scripts {
            let name = String(script.prefix { $0 != "(" })
            let arguments = script == name ? "()" : String(script.dropFirst(name.count))
            let url = try #require(Bundle.main.url(forResource: name, withExtension: "js"))
            sources.append(
                try String(contentsOf: url, encoding: .utf8)
                    + "\ninstall\(name.capitalized)\(arguments);")
        }
        let controller = configuration.userContentController
        controller.add(self, name: WebShell.pageHandlerName)
        controller.add(self, name: WebShell.menuHandlerName)
        controller.addScriptMessageHandler(
            PictureRelay(), contentWorld: .page, name: PictureRelay.name)
        for source in sources {
            controller.addUserScript(
                WKUserScript(
                    source: source, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        }
        webView.loadHTMLString(
            "<meta name='viewport' content='width=device-width'>" + html,
            baseURL: URL(string: "http://127.0.0.1/")!)
        try await wait { self.webView.estimatedProgress == 1 && !self.webView.isLoading }
    }

    func userContentController(
        _ controller: WKUserContentController, didReceive message: WKScriptMessage
    ) {
        // Menus are for another part of the app, and PageMenuTests looks at them.
        guard message.name == WebShell.pageHandlerName else { return }
        guard let json = message.body as? String, let parsed = PageMessage(json: json) else {
            Issue.record("The app doesn't understand \(message.body)")
            return
        }
        messages.append(parsed)
    }

    @discardableResult
    func run(_ script: String) async throws -> String? {
        try await webView.evaluateJavaScript(script + "\n;String(\(Self.result))") as? String
    }

    /// Scripts leave what they have to say here.
    private static let result = "window.result"

    func wait(until isDone: () -> Bool) async throws {
        for _ in 0..<250 where !isDone() { try await Task.sleep(for: .milliseconds(20)) }
        if !isDone() { throw TimedOut() }
    }

    /// The latest report of a kind, once there's one that will do.
    func report<Value>(
        _ kind: (PageMessage) -> Value?, where isRight: (Value) -> Bool = { _ in true }
    ) async throws -> Value {
        var latest: Value? { messages.lazy.compactMap(kind).last }
        do {
            try await wait { latest.map(isRight) ?? false }
        } catch {
            Issue.record("The latest report is \(String(describing: latest))")
            throw error
        }
        return try #require(latest)
    }
}
