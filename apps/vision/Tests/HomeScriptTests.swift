import Foundation
import Testing

@testable import BBVision

/// Runs home.js over what plugins add below the message box for a new thread.
@MainActor
struct HomeScriptTests {
    private static func section(_ plugin: String) -> String {
        """
        <section><h2>\(plugin)</h2><div data-bb-plugin="\(plugin)" style="height: 2000px"></div></section>
        """
    }

    private static func page(_ sections: String) -> String {
        """
        <body style="margin: 0"><div><div id="box" style="height: 100px"></div>
        <div data-testid="plugin-homepage-sections">\(sections)</div></div>
        """
    }

    private func frame(_ message: PageMessage) -> PageConversation.State.Frame?? {
        if case .home(let frame) = message { .some(frame) } else { nil }
    }

    private static let look = """
        result = getComputedStyle(document.querySelector("section")).visibility;
        """

    @Test func givesItsPlaceToTheAppsDecisions() async throws {
        let page = try await ScriptedPage(
            Self.page(Self.section("decisions")), scripts: "home")
        try await Task.sleep(for: .milliseconds(200))
        #expect(page.messages.isEmpty)
        #expect(try await page.run(Self.look) == "visible")

        try await page.run("__bbVisionHome.take(true)")
        let place = try #require(try await page.report(frame) { $0 != nil })
        #expect(place.y == 100 && place.height == 500 && place.width == 400)
        #expect(try await page.run(Self.look) == "hidden")
        // More lines in the message box move it down.
        try await page.run("document.getElementById('box').style.height = '160px'")
        _ = try await page.report(frame) { $0?.y == 160 }

        try await page.run("__bbVisionHome.take(false)")
        _ = try await page.report(frame) { $0 == nil }
        #expect(try await page.run(Self.look) == "visible")
    }

    @Test func leavesOtherPluginsAlone() async throws {
        let page = try await ScriptedPage(
            Self.page(Self.section("decisions") + Self.section("weather")), scripts: "home")
        try await page.run("__bbVisionHome.take(true)")
        try await Task.sleep(for: .milliseconds(200))
        #expect(page.messages.isEmpty)
        #expect(try await page.run(Self.look) == "visible")
    }
}
