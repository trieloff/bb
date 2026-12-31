import Foundation
import Testing

@testable import BBVision

@MainActor
struct ConversationScriptTests {
    /// A thread's page as bb builds it, as far as the script looks at it.
    private static let page = """
        <style>
        body { margin: 0; background: #fff }
        main { background: rgb(10, 20, 30) }
        .bg-background { background: rgb(10, 20, 30) }
        [data-page-scroll-viewport] { height: 400px; margin-top: 50px; overflow: auto }
        [data-scroll-footer] { position: sticky; bottom: 0; height: 100px }
        [data-scroll-footer] > div { background: rgb(10, 20, 30); height: 100px }
        dialog { position: fixed; top: 100px; left: 0; width: 200px; height: 200px;
          margin: 0; padding: 0; border: 0; box-sizing: border-box }
        </style>
        <main data-sidebar="inset"><section data-thread-window>
          <div data-page-scroll-viewport><div>
            <div id="messages" style="height: 900px">
              <a href="/tmp/a%20b.md" onclick="window.opened = 'file'; return false">a b.md</a>
            </div>
            <div data-scroll-footer><div id="box">Message</div></div>
          </div></div>
        </section></main>
        <dialog id="sheet"><p>Rename</p></dialog>
        <script>history.replaceState(null, "", "/projects/proj_a/threads/thr_abcdefghjk")</script>
        """

    private func style(_ page: ScriptedPage, _ element: String, _ property: String) async throws
        -> String?
    {
        try await page.run(
            "window.result = getComputedStyle(document.querySelector('\(element)')).\(property)")
    }

    private func state(_ message: PageMessage) -> PageConversation.State?? {
        if case .conversation(let state) = message { .some(state) } else { nil }
    }

    @Test func saysWhereTheMessagesGo() async throws {
        let page = try await ScriptedPage(Self.page, scripts: "conversation")
        let state = try await page.report(self.state) { $0 != nil }
        #expect(state?.threadID == "thr_abcdefghjk")
        #expect(state?.frame == .init(x: 0, y: 50, width: 400, height: 400))
        #expect(state?.covers == [])
    }

    @Test func hidesThePagesMessagesOnlyWhileTheAppShowsThem() async throws {
        let page = try await ScriptedPage(Self.page, scripts: "conversation")
        _ = try await page.report(state) { $0 != nil }
        #expect(try await style(page, "#messages", "visibility") == "hidden")
        #expect(try await style(page, "#box", "visibility") == "visible")
        #expect(try await style(page, "#box", "backgroundColor") == "rgba(0, 0, 0, 0)")
        try await page.run("__bbVisionConversation.take(false)")
        #expect(try await style(page, "#messages", "visibility") == "visible")
        #expect(try await style(page, "#box", "backgroundColor") == "rgb(10, 20, 30)")
    }

    @Test func noticesThatThePageMovedWithNothingElseTellingOfIt() async throws {
        let page = try await ScriptedPage(Self.page, scripts: "conversation")
        _ = try await page.report(state) { $0?.frame.y == 50 }
        try await Task.sleep(for: .seconds(1))
        try await page.run(
            "document.styleSheets[0].insertRule("
                + "'[data-page-scroll-viewport] { margin-top: 80px !important }', 0)")
        _ = try await page.report(state) { $0?.frame.y == 80 }
    }

    /// What a script changes brings all of them to look again. If one of them
    /// did so each time, they'd never stop.
    @Test func leavesTheSettledPageInPeace() async throws {
        let page = try await ScriptedPage(
            Self.page, scripts: "menus", "toolbar", "places", "conversation", "box",
            "dialogs", "notices", "home")
        _ = try await page.report(state) { $0 != nil }
        try await page.run(
            """
            var changes = [];
            new MutationObserver((records) => changes.push(...records)).observe(document, {
              attributes: true, characterData: true, childList: true, subtree: true });
            """)
        try await rest(looks: 25) { try await page.run("result = changes.length") }
        try await page.run(#"changes = []; document.getElementById("box").title = "Changed";"#)
        try await Task.sleep(for: .seconds(1))
        #expect(
            try await page.run(
                "result = changes.map((change) => change.target.id + change.type).join()")
                == "boxattributes")
    }

    @Test func reportsWhatLiesOverTheMessages() async throws {
        let page = try await ScriptedPage(Self.page, scripts: "conversation")
        _ = try await page.report(state) { $0 != nil }
        try await page.run("document.getElementById('sheet').show()")
        let state = try await page.report(self.state) { $0?.covers.isEmpty == false }
        #expect(state?.covers == [.init(x: 0, y: 100, width: 200, height: 200)])
        try await page.run("document.getElementById('sheet').close()")
        _ = try await page.report(self.state) { $0?.covers.isEmpty == true }
    }

    /// The app has a button of its own that leads to the end. The page's lay over the box
    /// on low screens, and brought the page to the front.
    @Test func hidesThePagesWayToTheEnd() async throws {
        let page = try await ScriptedPage(Self.page, scripts: "conversation")
        _ = try await page.report(state) { $0 != nil }
        try await page.run(
            """
            document.querySelector("[data-scroll-footer]").insertAdjacentHTML("afterbegin",
              `<button id="end" aria-label="Scroll to latest event" style="position: absolute;
                 left: 184px; top: -28px; width: 32px; height: 32px">↓</button>`);
            document.getElementById("sheet").show();
            """)
        let state = try await page.report(self.state) { $0?.covers.isEmpty == false }
        #expect(state?.covers == [.init(x: 0, y: 100, width: 200, height: 200)])
        #expect(try await style(page, "#end", "visibility") == "hidden")
    }

    @Test func staysClearOfWhatThePageHasBesideTheMessages() async throws {
        let page = try await ScriptedPage(Self.page, scripts: "conversation")
        _ = try await page.report(state) { $0?.frame.width == 400 }
        // Its wrapper takes no touches, so only the card itself is in the way.
        try await page.run(
            """
            document.querySelector("section").insertAdjacentHTML("beforeend",
              `<div data-scroll-overlay
                 style="position: fixed; inset: 0; pointer-events: none">
                 <div data-thread-rail style="position: absolute; right: 10px; top: 60px;
                   width: 90px; height: 80px; pointer-events: auto">Changes</div></div>`)
            """)
        let state = try await page.report(self.state) { $0?.frame.width == 300 }
        #expect(state?.covers == [])
        try await page.run("document.querySelector('[data-thread-rail]').hidden = true")
        _ = try await page.report(self.state) { $0?.frame.width == 400 }
    }

    @Test func onlyCountsWhatTakesTouchesAsACover() async throws {
        let page = try await ScriptedPage(Self.page, scripts: "conversation")
        _ = try await page.report(state) { $0 != nil }
        try await page.run(
            """
            document.body.insertAdjacentHTML("beforeend",
              `<div style="position: fixed; inset: 0; pointer-events: none">
                 <p style="position: absolute; margin: 0; left: 0; top: 60px; width: 200px;
                   height: 120px; pointer-events: auto"><b>Saved</b></p></div>`)
            """)
        let state = try await page.report(self.state) { $0?.covers.isEmpty == false }
        #expect(state?.covers == [.init(x: 0, y: 60, width: 200, height: 120)])
    }

    /// bb has its sidebar button in a holder over the corner of every thread. Hidden, as the
    /// app has a button of its own, it brought the page to the front.
    @Test func overlooksTheHolderOfAHiddenButton() async throws {
        let page = try await ScriptedPage(
            Self.page + """
                <div id="holder" style="position: fixed; left: 0; top: 40px; width: 48px; height: 48px">
                  <button data-sidebar="trigger">Toggle sidebar</button></div>
                """, scripts: "toolbar", "conversation")
        let state = try await page.report(self.state) { $0 != nil }
        #expect(state?.covers == [.init(x: 0, y: 40, width: 48, height: 48)])
        try await page.run(#"__bbVisionToolbar.take(["list"])"#)
        _ = try await page.report(self.state) { $0?.covers.isEmpty == true }
    }

    @Test func leavesOtherPagesAndSplitViewsAlone() async throws {
        let page = try await ScriptedPage(Self.page, scripts: "conversation")
        _ = try await page.report(state) { $0 != nil }
        try await page.run(
            """
            document.querySelector("main").insertAdjacentHTML("beforeend",
              "<section data-thread-window>Another thread</section>")
            """)
        _ = try await page.report(state) { $0 == nil }
        #expect(try await style(page, "#messages", "visibility") == "visible")
    }

    @Test func readsTheColoursOfTheTheme() async throws {
        let page = try await ScriptedPage(
            Self.page + "<style>:root { --background: #123456 }</style>",
            scripts: "conversation")
        let json = try await page.run(
            "window.result = __bbVisionConversation.look('[\"--background\"]')")
        let look = try JSONDecoder().decode(PageLook.Look.self, from: Data(#require(json).utf8))
        #expect(!look.isDark && look.tokens == ["--background": "#123456"])
    }
}
