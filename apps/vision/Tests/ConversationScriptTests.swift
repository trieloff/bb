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
        let page = try await ScriptedPage(Self.page, scripts: "conversation(true, true)")
        let state = try await page.report(self.state) { $0 != nil }
        #expect(state?.threadID == "thr_abcdefghjk")
        #expect(state?.frame == .init(x: 0, y: 50, width: 400, height: 400))
        #expect(state?.footer == 100)
        #expect(state?.covers == [])
        #expect(state?.color == [10, 20, 30])
    }

    @Test func hidesThePagesMessagesOnlyWhileTheAppShowsThem() async throws {
        let page = try await ScriptedPage(Self.page, scripts: "conversation(true, true)")
        _ = try await page.report(state) { $0 != nil }
        #expect(try await style(page, "#messages", "visibility") == "hidden")
        #expect(try await style(page, "#box", "visibility") == "visible")
        #expect(try await style(page, "#box", "backgroundColor") == "rgba(0, 0, 0, 0)")
        try await page.run("__bbVisionConversation.take(false)")
        #expect(try await style(page, "#messages", "visibility") == "visible")
        #expect(try await style(page, "#box", "backgroundColor") == "rgb(10, 20, 30)")
    }

    @Test func leavesThePagesColorsWhereTheAppIsOnTop() async throws {
        let page = try await ScriptedPage(Self.page, scripts: "conversation(true, false)")
        _ = try await page.report(state) { $0 != nil }
        #expect(try await style(page, "#messages", "visibility") == "hidden")
        #expect(try await style(page, "#box", "backgroundColor") == "rgb(10, 20, 30)")
    }

    @Test func reportsWhatLiesOverTheMessages() async throws {
        let page = try await ScriptedPage(Self.page, scripts: "conversation(true, true)")
        _ = try await page.report(state) { $0 != nil }
        try await page.run("document.getElementById('sheet').show()")
        let state = try await page.report(self.state) { $0?.covers.isEmpty == false }
        #expect(state?.covers == [.init(x: 0, y: 100, width: 200, height: 200)])
        try await page.run("document.getElementById('sheet').close()")
        _ = try await page.report(self.state) { $0?.covers.isEmpty == true }
    }

    @Test func leavesOtherPagesAndSplitViewsAlone() async throws {
        let page = try await ScriptedPage(Self.page, scripts: "conversation(true, true)")
        _ = try await page.report(state) { $0 != nil }
        try await page.run(
            """
            document.querySelector("main").insertAdjacentHTML("beforeend",
              "<section data-thread-window>Another thread</section>")
            """)
        _ = try await page.report(state) { $0 == nil }
        #expect(try await style(page, "#messages", "visibility") == "visible")
    }

    @Test func opensThePagesOwnLink() async throws {
        let page = try await ScriptedPage(Self.page, scripts: "conversation(true, true)")
        _ = try await page.report(state) { $0 != nil }
        let known = "__bbVisionConversation.openLink('/tmp/a b.md')"
        #expect(try await page.run("window.result = \(known) + ' ' + window.opened") == "true file")
        let unknown = "__bbVisionConversation.openLink('/tmp/c.md')"
        #expect(try await page.run("window.result = \(unknown)") == "false")
    }
}
