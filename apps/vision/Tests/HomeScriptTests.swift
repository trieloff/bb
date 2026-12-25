import Testing

@testable import BBVision

/// Runs home.js over what plugins add below the message box for a new thread.
@MainActor
struct HomeScriptTests {
    private static func section(_ plugin: String) -> String {
        """
        <section><h2>\(plugin)</h2><div data-bb-plugin="\(plugin)"></div></section>
        """
    }

    private static func page(_ sections: String) -> String {
        """
        <body><div data-testid="plugin-homepage-sections">\(sections)</div></body>
        """
    }

    private static let look = """
        result = String(document.querySelector("section").getClientRects().length);
        """

    @Test func hidesWhatTheInboxHas() async throws {
        let page = try await ScriptedPage(Self.page(Self.section("decisions")), scripts: "home")
        #expect(try await page.run(Self.look) == "1")
        try await page.run("__bbVisionHome.take(true)")
        #expect(try await page.run(Self.look) == "0")
        try await page.run("__bbVisionHome.take(false)")
        #expect(try await page.run(Self.look) == "1")
    }

    @Test func leavesOtherPluginsAlone() async throws {
        let page = try await ScriptedPage(
            Self.page(Self.section("decisions") + Self.section("weather")), scripts: "home")
        // What the app has may be from the page before.
        try await page.run("__bbVisionHome.take(true)")
        #expect(try await page.run(Self.look) == "1")
    }
}
