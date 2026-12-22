import Foundation
import Testing
import WebKit

@testable import BBVision

/// Runs page.js in a real web view, beside a button marked up as bb's is.
@MainActor
struct PageScriptTests {
    private final class Inbox: NSObject, WKScriptMessageHandler {
        var messages: [PageMessage] = []
        func userContentController(
            _ controller: WKUserContentController, didReceive message: WKScriptMessage
        ) {
            (message.body as? String).flatMap(PageMessage.init(json:)).map { messages.append($0) }
        }
    }

    @Test func handsTheListButtonAndThemeToTheApp() async throws {
        let inbox = Inbox()
        let source = try #require(Bundle.main.url(forResource: "page", withExtension: "js"))
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.userContentController.add(inbox, name: WebShell.pageHandlerName)
        configuration.userContentController.addUserScript(
            WKUserScript(
                source: try String(contentsOf: source, encoding: .utf8) + "\ninstallPage();",
                injectionTime: .atDocumentStart, forMainFrameOnly: true))
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.loadHTMLString(
            """
            <button data-sidebar="trigger"><svg></svg></button><button id="other"></button>
            <script>var clicks = []; document.addEventListener("click", (e) => clicks.push(e.target.id));</script>
            """, baseURL: URL(string: "http://127.0.0.1/")!)

        func expect(_ messages: [PageMessage]) async {
            for _ in 0..<150 where inbox.messages != messages {
                try? await Task.sleep(for: .milliseconds(20))
            }
            #expect(inbox.messages == messages)
        }
        await expect([.theme(nil)])
        for _ in 0..<150 where webView.isLoading { try await Task.sleep(for: .milliseconds(20)) }

        let clicks =
            try await webView.evaluateJavaScript(
                """
                document.querySelector("svg").dispatchEvent(new MouseEvent("click", { bubbles: true }));
                document.getElementById("other").click();
                clicks.join()
                """) as? String
        #expect(clicks == "other", "The page opened its own sidebar too")
        await expect([.theme(nil), .sidebar])

        _ = try await webView.evaluateJavaScript(
            """
            localStorage.setItem("bb.theme", "dark");
            document.documentElement.classList.add("dark"); true
            """)
        await expect([.theme(nil), .sidebar, .theme(.dark)])
    }
}
