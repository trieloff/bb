import Foundation
import Testing
import UIKit
import WebKit

@testable import BBVision

/// Shows a web view in the app's window for as long as this lives. WebKit slows
/// down the scripts of a page nobody can see.
@MainActor
final class Staged {
    private let webView: WKWebView

    init(_ webView: WKWebView) throws {
        self.webView = webView
        let window = try #require(
            UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
                .flatMap(\.windows).first)
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        window.insertSubview(webView, at: 0)
    }

    isolated deinit { webView.removeFromSuperview() }
}

/// A window of a test's own. The test may let go of it on any thread, while SwiftUI
/// is about to draw in it. So it's emptied on the main one first.
@MainActor
final class StagedWindow {
    let window: UIWindow

    init(size: CGSize) throws {
        let scene = try #require(
            UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        window = UIWindow(windowScene: scene)
        window.frame = CGRect(origin: .zero, size: size)
    }

    isolated deinit {
        window.isHidden = true
        window.rootViewController = nil
    }
}

/// A turn with WebKit, for as long as this lives. All tests run at once, and on a slow Mac all
/// their pages together take minutes to load. A few at a time are each there in a moment.
@MainActor
final class PageTurn {
    private static var taken = 0

    init() async {
        _ = await soon(within: .seconds(300)) { Self.taken < 4 }
        Self.taken += 1
    }

    isolated deinit { Self.taken -= 1 }
}

/// A real web view with some of the app's page scripts, and what they report.
@MainActor
final class ScriptedPage {
    struct TimedOut: Error {}

    private(set) var messages: [PageMessage] = []
    /// What a page beside the thread tells.
    private(set) var sideMessages: [String] = []
    let webView: WKWebView
    private let staged: Staged
    private let turn: PageTurn

    /// `scripts` are names of files, each with a function to install it, and
    /// what that takes, if anything: "conversation(true)". They find
    /// the bridge's `window.bb.native` there, as in the app, and what `earlier`
    /// does.
    init(_ html: String, earlier: String = "", scripts: String...) async throws {
        turn = await PageTurn()
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        webView = WKWebView(
            frame: CGRect(x: 0, y: 0, width: 400, height: 600), configuration: configuration)
        staged = try Staged(webView)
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
        let listener = Listener(page: self)
        controller.add(listener, name: WebShell.pageHandlerName)
        controller.add(listener, name: WebShell.menuHandlerName)
        controller.add(listener, name: SidePage.handlerName)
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

    /// The web view keeps this, which mustn't keep the page in turn.
    private final class Listener: NSObject, WKScriptMessageHandler {
        weak var page: ScriptedPage?

        init(page: ScriptedPage) { self.page = page }

        func userContentController(
            _ controller: WKUserContentController, didReceive message: WKScriptMessage
        ) {
            page?.receive(message)
        }
    }

    private func receive(_ message: WKScriptMessage) {
        if message.name == SidePage.handlerName { sideMessages.append(message.body as? String ?? "") }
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
        guard script.contains("await ") else {
            return try await webView.evaluateJavaScript(script + "\n;String(\(Self.result))")
                as? String
        }
        return try await webView.callAsyncJavaScript(
            script.replacing("result =", with: "\(Self.result) =")
                + "\n;return String(\(Self.result))",
            contentWorld: .page) as? String
    }

    /// Scripts leave what they have to say here.
    private static let result = "window.result"

    func wait(until isDone: () -> Bool) async throws {
        guard await soon(isDone) else { throw TimedOut() }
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
