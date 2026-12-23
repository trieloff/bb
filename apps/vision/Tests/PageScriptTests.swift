import Foundation
import Testing

@testable import BBVision

/// Runs page.js beside a button marked up as bb's is.
@MainActor
struct PageScriptTests {
    @Test func handsTheListButtonAndThemeToTheApp() async throws {
        let page = try await ScriptedPage(
            """
            <button data-sidebar="trigger"><svg></svg></button><button id="other"></button>
            <script>var clicks = []; document.addEventListener("click", (e) => clicks.push(e.target.id));</script>
            """, scripts: "page")
        try await page.wait { page.messages == [.theme(nil)] }

        let clicks = try await page.run(
            """
            document.querySelector("svg").dispatchEvent(new MouseEvent("click", { bubbles: true }));
            document.getElementById("other").click();
            result = clicks.join();
            """)
        #expect(clicks == "other", "The page opened its own sidebar too")
        try await page.wait { page.messages == [.theme(nil), .sidebar] }

        try await page.run(
            """
            localStorage.setItem("bb.theme", "dark");
            document.documentElement.classList.add("dark");
            """)
        try await page.wait { page.messages == [.theme(nil), .sidebar, .theme(.dark)] }
    }
}
