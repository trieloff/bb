import Foundation
import SwiftUI
import Testing
import UIKit
import WebKit

@testable import BBVision

@MainActor
struct PageStyleTests {
    /// A larger page must still fit its window.
    @Test func scalingLaysThePageOutAgain() async throws {
        let scene = try #require(
            UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 1000, height: 600)
        let view = WKWebView(frame: window.bounds)
        window.addSubview(view)
        window.isHidden = false
        defer { window.isHidden = true }
        view.loadHTMLString(
            """
            <!doctype html><meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
            <body style="margin:0">page</body>
            """, baseURL: nil)

        func width() async -> Double? {
            try? await view.evaluateJavaScript(
                "document.readyState === 'complete' ? document.documentElement.clientWidth : -1")
                as? Double
        }
        func settles(at expected: Double) async -> Bool {
            for _ in 0..<100 {
                if let width = await width(), abs(width - expected) <= 1 { return true }
                try? await Task.sleep(for: .milliseconds(50))
            }
            return false
        }
        #expect(await settles(at: 1000))
        for (scale, expected) in [(1.25, 800.0), (1.0, 1000.0), (0.8, 1250.0), (1.0, 1000.0)] {
            for isHeld in [false, true] {
                let script = PageStyle.scaleScript(scale, isHeld: isHeld)
                _ = try await view.evaluateJavaScript(script + "; true")
                let width = await width()
                #expect(await settles(at: expected), "At \(scale) the page is \(width ?? -1) wide")
            }
        }
    }

    #if os(iOS)
        /// Whatever theme is chosen in bb, its pages look like the app's lists.
        @Test(arguments: [false, true])
        func putsPagesOnTheGroundOfTheLists(isDark: Bool) async throws {
            let page = try await ScriptedPage(
                """
                <style>
                :root, .light { --canvas: #eff1f5; --ink: #4c4f69; --card: var(--canvas) }
                .dark { --canvas: #1e1e2e; --ink: #cdd6f4 }
                body { background: var(--canvas) }
                #card { background: var(--card) }
                </style>
                <div id="card">Card</div>
                """, earlier: PageStyle(usesGlass: false).script)
            try await page.run("document.documentElement.classList.toggle('dark', \(isDark))")
            let traits = UITraitCollection(userInterfaceStyle: isDark ? .dark : .light)
            for (element, shade) in [("body", Shade.ground), ("#card", .paper)] {
                let painted = try await page.run(
                    "window.result = getComputedStyle(document.querySelector('\(element)'))"
                        + ".backgroundColor")
                var (red, green, blue) = (CGFloat.zero, CGFloat.zero, CGFloat.zero)
                UIColor(shade.resolve(in: EnvironmentValues())).resolvedColor(with: traits)
                    .getRed(&red, green: &green, blue: &blue, alpha: nil)
                let parts = [red, green, blue].map { String(Int(($0 * 255).rounded())) }
                #expect(painted == "rgb(\(parts.joined(separator: ", ")))")
            }
        }
    #endif
}
