import Foundation
import Testing

@testable import BBVision

@MainActor
struct ContextScriptTests {
    private static let rows = """
        <div data-thread-context-card-rows><div data-thread-context-card-body>
          <div data-bb-plugin-root>
            <div data-thread-context-card-row-frame>
              <button data-thread-context-card-row title="All changes" onclick="window.pressed = 'changes'">
                <svg data-icon="FileDiff"></svg><span>Changes</span>
                <span data-thread-context-card-row-trailing><span>+12</span><span>−3</span></span>
              </button>
            </div>
            <div data-thread-context-card-row-frame>
              <button data-thread-context-card-row>
                <span><svg data-icon="GitPullRequest"></svg></span>
                <span><span>#208</span> <span>Upgrade</span></span>
                <span data-thread-context-card-row-trailing><i aria-label="2 failing"></i></span>
              </button>
              <span data-thread-context-card-row-action>
                <button aria-label="Pull request actions" onpointerdown="window.pressed = 'menu'">
                  <svg data-icon="MoreHorizontal"></svg></button>
              </span>
            </div>
          </div>
        </div></div>
        """

    private static let sections = """
        <section data-thread-context-card-section><div data-thread-context-card-body>
          <div data-bb-plugin-root><section aria-label="Connections">
            <div><div><h3><button aria-expanded="true"><span>Connections</span><span>5</span></button></h3></div>
              <button>Manage</button></div>
            <div><ul>
              <div data-thread-context-card-row-frame>
                <div data-thread-context-card-row title="wiki: http://127.0.0.1">
                  <span><svg data-icon="Plug02"></svg></span><span>wiki</span>
                  <span data-thread-context-card-row-trailing><span>Needs sign-in</span>
                    <button role="switch" aria-checked="true" aria-label="wiki in this thread"
                      onclick="this.setAttribute('aria-checked', 'false')"></button></span>
                </div>
              </div>
              <li><button aria-expanded="false"><svg data-icon="ChevronDown"></svg><span>4 more</span></button></li>
            </ul></div>
          </section></div>
        </div></section>
        <section data-thread-context-card-section><div data-thread-context-card-body>
          <div data-bb-plugin-root></div></div></section>
        """

    /// The card beside a thread's messages as bb builds it, as far as the
    /// script looks at it.
    private static func page(_ contents: String) -> String {
        """
        <style>
        body { margin: 0 }
        [data-scroll-overlay] { position: absolute; inset: 40px 12px auto auto; height: 412px }
        [data-thread-context-card] { width: 288px }
        </style>
        <div data-scroll-overlay><div data-thread-context-card>\(contents)
          <div data-thread-context-card-empty style="display: none">Nothing to show yet</div>
        </div></div>
        """
    }

    private func state(_ message: PageMessage) -> PageContext.State?? {
        if case .context(let state) = message { .some(state) } else { nil }
    }

    @Test func readsTheCardBesideTheMessages() async throws {
        let page = try await ScriptedPage(
            Self.page(Self.rows + Self.sections), scripts: "toolbar", "context")
        let state = try #require(try await page.report(self.state) { $0 != nil })
        #expect(state.isPinned && !state.isCovered)
        #expect(state.frame.y == 40)
        #expect(state.frame.width == 288)
        #expect(state.frame.height == 400)
        #expect(state.sections.map(\.title) == [nil, "Connections"])

        let rows = state.sections[0].rows
        #expect(rows.map(\.title) == ["Changes", "#208 Upgrade"])
        #expect(rows.map(\.icon) == ["FileDiff", "GitPullRequest"])
        #expect(rows.map(\.detail) == ["+12 −3", "2 failing"])
        #expect(rows.allSatisfy { $0.isPressable && $0.toggle == nil })
        #expect(rows[1].actions.map(\.title) == ["Pull request actions"])

        let connections = state.sections[1]
        #expect(connections.count == "5" && connections.toggleID != nil)
        #expect(connections.actions.map(\.title) == ["Manage"])
        #expect(connections.rows.map(\.title) == ["wiki", "4 more"])
        #expect(connections.rows[0].detail == "Needs sign-in")
        #expect(connections.rows[0].toggle?.isOn == true && !connections.rows[0].isPressable)
        #expect(connections.rows[1].isExpanded == false)
        #expect(
            try await page.run(
                "window.result = getComputedStyle(document.querySelector('[data-thread-context-card]')).opacity"
            ) == "0")
    }

    @Test func pressesWhatIsOnIt() async throws {
        let page = try await ScriptedPage(
            Self.page(Self.rows + Self.sections), scripts: "toolbar", "context")
        let state = try #require(try await page.report(self.state) { $0 != nil })
        let rows = state.sections[0].rows
        try await page.run("__bbVisionContext.press('\(rows[0].id)')")
        #expect(try await page.run("window.result = window.pressed") == "changes")
        try await page.run("__bbVisionContext.press('\(rows[1].actions[0].id)')")
        #expect(try await page.run("window.result = window.pressed") == "menu")
        let toggle = try #require(state.sections[1].rows[0].toggle)
        try await page.run("__bbVisionContext.press('\(toggle.id)')")
        let next = try await page.report(self.state) {
            $0??.sections[1].rows[0].toggle?.isOn == false
        }
        #expect(next != nil)
    }

    /// What the page makes of something, once it's as expected.
    private func expect(_ page: ScriptedPage, _ value: String, _ wanted: String) async throws {
        for _ in 0..<50 {
            if try await page.run("window.result = \(value)") == wanted { return }
            try await Task.sleep(for: .milliseconds(40))
        }
        #expect(try await page.run("window.result = \(value)") == wanted)
    }

    @Test func leavesWhatItDoesNotKnowToThePage() async throws {
        let strange =
            "<section data-thread-context-card-section><div data-thread-context-card-body>"
            + "<div data-bb-plugin-root><p>A chart</p></div></div></section>"
        let page = try await ScriptedPage(
            Self.page(Self.rows + strange), scripts: "toolbar", "context")
        let card = "document.querySelector('[data-thread-context-card]')"
        try await expect(page, "getComputedStyle(\(card)).opacity", "1")
        #expect(!page.messages.contains { state($0)??.isPinned == true })
    }

    /// The app has things to say about a thread also where the page has none.
    @Test func keepsItsPlaceWhileThePageHasNothingToShow() async throws {
        let empty =
            "<div data-thread-context-card-rows><div data-thread-context-card-body>"
            + "<div data-bb-plugin-root></div></div></div>"
        let page = try await ScriptedPage(
            """
            <style>[data-thread-context-card] { width: 288px }</style>
            <div data-page-scroll-viewport style="width: 1000px"><div id="messages"></div></div>
            """ + Self.page(empty).replacing(/<style>(.|\n)*<\/style>/, with: ""),
            scripts: "toolbar", "context")
        let state = try #require(try await page.report(self.state) { $0 != nil })
        #expect(state.isPinned && state.frame.width == 288)
        #expect(state.sections.isEmpty)
        // Its own width and margin.
        try await expect(
            page, "getComputedStyle(document.getElementById('messages')).paddingInlineEnd", "312px")
    }

    @Test func tellsWhatWasOpenedFromTheBar() async throws {
        let page = try await ScriptedPage(
            """
            <script>
            document.addEventListener("pointerdown", function () {
              document.querySelector("[data-radix-popper-content-wrapper]").remove()
            })
            </script>
            <div data-radix-popper-content-wrapper><div role="dialog">
              <div data-thread-context-card>\(Self.rows)</div></div></div>
            """, scripts: "toolbar", "context")
        let state = try #require(try await page.report(self.state) { $0 != nil })
        #expect(!state.isPinned && state.sections[0].rows.count == 2)
        try await page.run("__bbVisionContext.close()")
        #expect(try await page.report(self.state) { $0 == .some(nil) } == .some(nil))
    }
}
