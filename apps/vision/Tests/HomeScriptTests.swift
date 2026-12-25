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

    /// On a phone the message box is docked, and the list scrolls behind it.
    @Test func endsAboveADockedMessageBox() async throws {
        let page = try await ScriptedPage(
            """
            <body style="margin: 0">
            <div data-testid="root-compose-compact-scroll-viewport"
              style="position: absolute; inset: 56px 0 0; overflow: auto"><div style="height: 300px"></div>
            <div style="padding: 0 16px"><div data-testid="plugin-homepage-sections">
            \(Self.section("decisions"))</div></div></div>
            <div data-testid="root-compose-compact-composer" id="box"
              style="position: absolute; inset: auto 0 0; height: 200px"></div>
            """, scripts: "home")
        try await page.run("__bbVisionHome.take(true)")
        let place = try #require(try await page.report(frame) { $0 != nil })
        #expect(place.x == 16 && place.width == 368)
        #expect(place.y == 56 && place.height == 344)
        try await page.run("document.getElementById('box').style.height = '260px'")
        _ = try await page.report(frame) { $0?.height == 284 }
    }

    /// Going to the page from a thread, the message box comes last.
    @Test func followsAMessageBoxThatComesLater() async throws {
        let page = try await ScriptedPage(
            """
            <body style="margin: 0">
            <div data-testid="root-compose-compact-scroll-viewport"
              style="position: absolute; inset: 0; overflow: auto">
            <div data-testid="plugin-homepage-sections">\(Self.section("decisions"))</div></div>
            """, scripts: "home")
        try await page.run("__bbVisionHome.take(true)")
        _ = try await page.report(frame) { $0?.height == 600 }
        try await page.run(
            """
            document.body.insertAdjacentHTML("beforeend", '<div id="box" ' +
              'data-testid="root-compose-compact-composer" ' +
              'style="position: absolute; inset: auto 0 0; height: 1px"></div>');
            """)
        _ = try await page.report(frame) { $0?.height == 599 }
        try await page.run("document.getElementById('box').style.height = '200px'")
        _ = try await page.report(frame) { $0?.height == 400 }
    }

    @Test func leavesOtherPluginsAlone() async throws {
        let page = try await ScriptedPage(
            Self.page(Self.section("decisions") + Self.section("weather")), scripts: "home")
        // What the app has may be from the page before.
        try await page.run("__bbVisionHome.take(true)")
        _ = try await page.report(frame) { $0 == nil }
        #expect(try await page.run(Self.look) == "visible")
    }
}
