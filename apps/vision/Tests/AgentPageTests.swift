import SwiftUI
import Testing
import UIKit
import WebKit

@testable import BBVision

/// Pages an agent wrote, in the web view that keeps them apart.
@MainActor
struct AgentPageTests {
    @MainActor
    private final class Heard {
        var height: Double?
    }

    private let heard = Heard()
    private let window: UIWindow

    init() throws {
        let scene = try #require(
            UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 400, height: 600)
    }

    private func show(_ page: String) async throws -> WKWebView {
        let engine = try TimelineEngine()
        let look = PageLook.Look(isDark: true).json
        let document = try await engine.pageDocument(page, base: "http://bb.example.test/", look: look)
        let theme = try await engine.pageTheme(look)
        let heard = heard
        window.rootViewController = UIHostingController(
            rootView: AgentPageFrame(document: document, theme: theme) { heard.height = $0 })
        window.isHidden = false
        for _ in 0..<250 where heard.height == nil { try await Task.sleep(for: .milliseconds(20)) }
        var views: [UIView] = [window]
        while let view = views.popLast() {
            if let web = view as? WKWebView { return web }
            views += view.subviews
        }
        throw CancellationError()
    }

    @Test func tellsHowHighAPageIs() async throws {
        _ = try await show("<div style='height: 333px'>Tall</div>")
        let height = try #require(heard.height)
        #expect((333...420).contains(height))
    }

    /// What it finds out it can only tell by its height, 40 points and more for
    /// each. A document without an address reads as having no cookies.
    @Test func keepsAPageFromCookiesAndTheApp() async throws {
        _ = try await show(
            """
            <div id="told">?</div>
            <script>
            var reached = 0;
            try { document.cookie = "a=b"; if (document.cookie) reached |= 1 } catch (e) {}
            try { localStorage.length; reached |= 2 } catch (e) {}
            try { parent.document.title; reached |= 4 } catch (e) {}
            if (window.webkit && webkit.messageHandlers && webkit.messageHandlers.bbAgentPage)
              reached |= 8;
            if (window.bb || window.__bbVisionAgentPage) reached |= 16;
            document.getElementById("told").style.height = 500 + 40 * reached + "px";
            </script>
            """)
        let height = try #require(heard.height)
        #expect((500..<540).contains(height))
    }

    @Test func showsTheFrameInTheMiddleOfNothing() async throws {
        let view = try await show("<p>Hello</p>")
        #expect(view.configuration.websiteDataStore.isPersistent == false)
        let sandbox = try await view.evaluateJavaScript(
            "document.querySelector('iframe').getAttribute('sandbox')") as? String
        #expect(sandbox == "allow-scripts allow-forms")
        #expect(try await view.evaluateJavaScript("typeof window.__bbVisionAgentPage") as? String == "undefined")
    }

    @Test func leavesRoomAsTheWebAppDoes() {
        let written = AgentPage.source("<p>Something else</p>")
        #expect(PageHeights.height(of: written, reported: nil) == 224)
        #expect(PageHeights.height(of: written, reported: 900) == 900)
        let capped = AgentPage.file("a.html", source: nil, height: 300)
        #expect(PageHeights.height(of: capped, reported: nil) == 300)
        #expect(PageHeights.height(of: capped, reported: 900) == 300)
        #expect(PageHeights.height(of: capped, reported: 120) == 120)
    }
}
