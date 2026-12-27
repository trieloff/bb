import Foundation
import Testing

@testable import BBVision

/// Runs box.js over a page with a message box marked up as bb's is.
@MainActor
struct BoxScriptTests {
    private static let page = """
        <style>[hidden] { display: none } body { margin: 0 }</style>
        <div id="root"><div data-app-composer-role="primary"><div id="stack">
          <section id="queue" aria-label="Queued messages">Next</section>
          <div data-follow-up-composer><form data-promptbox onsubmit="log.push('submit'); return false">
            <div data-promptbox-action-row><div data-promptbox-standard-actions>
              <button type="button" aria-label="Prompt actions" id="plus">+</button>
              <button type="button" aria-label="Provider, model and reasoning: Fable">Fable</button>
              <button type="button" aria-label="Improve" aria-pressed="true" id="improve">
                <i data-icon="Sparkles"><svg width="10" height="10"></svg></i></button>
              <button type="button" aria-label="Start voice input">Mic</button>
              <button type="button" data-promptbox-project-control id="project">Shop</button>
              <button type="submit" data-promptbox-submit-action aria-label="Submit (Enter)">↑</button>
            </div></div>
          </form></div>
        </div></div></div>
        <script>
          var log = [];
          var openMenu = (items) => {
            var wrapper = document.createElement("div");
            wrapper.setAttribute("data-radix-popper-content-wrapper", "");
            wrapper.innerHTML = `<div role="menu" data-state="open">${items
              .map((item) => `<div role="menuitem">${item}</div>`).join("")}</div>`;
            wrapper.onclick = (event) => {
              log.push(event.target.textContent);
              wrapper.remove();
            };
            document.body.addEventListener("pointerdown", () => wrapper.remove(), { once: true });
            document.body.append(wrapper);
          };
          plus.addEventListener("click", () => openMenu(["Attach files", "Draw it"]));
          improve.addEventListener("click", () => log.push("improve"));
          project.addEventListener("click", () => openMenu(["Shop", "New project"]));
          document.querySelector("[data-promptbox-submit-action]").addEventListener("contextmenu",
            (event) => { event.preventDefault(); openMenu(["Queue", "Save as draft"]); });
        </script>
        """

    private func state(_ message: PageMessage) -> PageBox.State? {
        if case .box(let state) = message { state } else { nil }
    }

    private func open() async throws -> ScriptedPage {
        try await ScriptedPage(Self.page, scripts: "menus", "toolbar", "box")
    }

    private func sees(_ page: ScriptedPage, _ element: String) async throws -> Bool {
        try await page.run("result = getComputedStyle(\(element)).visibility") == "visible"
    }

    @Test func tellsWhatPluginsPutBesideTheBox() async throws {
        let page = try await open()
        let state = try await page.report(state) { $0.buttons.first?.picture != nil }
        #expect(state.hasMenu)
        #expect(state.buttons.map(\.title) == ["Improve"])
        #expect(state.buttons.first?.icon == "Sparkles" && state.buttons.first?.isOn == true)
        try await page.run("__bbVisionBox.press('\(try #require(state.buttons.first).id)')")
        #expect(try await page.run("result = log.join()") == "improve")
    }

    @Test func leavesItsPlaceToTheApp() async throws {
        let page = try await open()
        _ = try await page.report(state)
        #expect(try await sees(page, "queue"))
        try await page.run("__bbVisionBox.take(true, false, false)")
        #expect(try await !sees(page, "queue"))
        #expect(try await !sees(page, "plus"))
        try await page.run("__bbVisionBox.take(false, false, false)")
        #expect(try await sees(page, "plus"))
        try await page.run("__bbVisionBox.take(true, false, true)")
        #expect(try await !sees(page, "root"))
    }

    /// An archived thread has no message box, but may still have an agent at work.
    @Test func leavesItsPlaceToTheAppWithoutABox() async throws {
        let page = try await ScriptedPage(
            """
            <div data-promptbox-shell><div>
              <section id="work" aria-label="Background agents">Running</section>
              <section id="past" aria-label="Thread history">Archived</section>
            </div></div>
            """, scripts: "menus", "toolbar", "box")
        let height = "result = String(work.offsetHeight > 0) + (past.offsetHeight > 0)"
        #expect(try await page.run(height) == "truetrue")
        try await page.run("__bbVisionBox.take(true, false, false)")
        #expect(try await page.run(height) == "falsetrue")
    }

    /// An agent's question the app can't ask, and a card of a plugin that it can't
    /// read, still show.
    @Test func keepsWhatOnlyThePageCanShow() async throws {
        let page = try await open()
        try await page.run("__bbVisionBox.take(true, true, false)")
        #expect(try await page.report(state).left == nil)
        try await page.run(
            """
            stack.insertAdjacentHTML("afterbegin",
              `<div id="ask" data-testid="approval-banner" style="height: 80px">May I?</div>`);
            """)
        var state = try await page.report(self.state) { $0.isAsking }
        #expect(state.left?.height == 80)
        #expect(try await sees(page, "ask"))
        #expect(try await !sees(page, "plus"))

        // The app asks itself now.
        try await page.run("__bbVisionBox.take(true, false, false)")
        state = try await page.report(self.state) { !$0.isAsking }
        #expect(state.left == nil)
        #expect(try await !sees(page, "ask"))

        try await page.run("ask.dataset.testid = 'chart'; ask.id = 'chart'; chart.hidden = false")
        try await page.run("chart.toggleAttribute('open')")
        state = try await page.report(self.state) { $0.left != nil }
        #expect(!state.isAsking)
        #expect(try await sees(page, "chart"))
    }

    @Test func tellsWhatOpensOverThePage() async throws {
        let page = try await open()
        #expect(try await page.report(state).layers.isEmpty)
        try await page.run(
            """
            document.body.insertAdjacentHTML("beforeend",
              `<div data-radix-popper-content-wrapper id="popper"
                style="position: fixed; left: 10px; top: 20px; width: 100px; height: 50px">
                <input></div>`)
            """)
        let state = try await page.report(self.state) { !$0.layers.isEmpty }
        #expect(state.layers == [.init(x: 10, y: 20, width: 100, height: 50)])

        // The page's sidebar, which is closed.
        try await page.run(
            """
            document.body.insertAdjacentHTML("beforeend",
              '<div role="dialog" inert style="position: fixed; inset: 0 0 0 20px">Threads</div>')
            """)
        try await page.run("popper.remove()")
        _ = try await page.report(self.state) { $0.layers.isEmpty }
    }

    @Test func listsAndChoosesWhatPluginsAddToTheMenus() async throws {
        let page = try await open()
        try await page.run("__bbVisionBox.take(true, false, false)")
        let titles = """
            var menu = await __bbVisionBox.list(name);
            result = menu.sections.flatMap((section) => section.items).map((item) => item.title).join()
              + document.querySelectorAll("[role=menu]").length;
            """
        #expect(try await page.run("var name = 'plus';" + titles) == "Attach files,Draw it0")
        #expect(try await page.run("var name = 'send';" + titles) == "Queue,Save as draft0")
        try await page.run("result = await __bbVisionBox.pick('plus', 'Draw it')")
        try await page.run("result = await __bbVisionBox.pick('send', 'Save as draft')")
        try await page.run("result = await __bbVisionBox.pick('project', 'New project')")
        #expect(
            try await page.run("result = log.join()") == "Draw it,Save as draft,New project")
    }

    // MARK: - Drafts

    private static let key = "bb.promptbox.contents-proj_1-thr_1-3"

    private func draft(_ message: PageMessage) -> String?? {
        if case .draft(let key, let draft) = message, key == Self.key { draft } else { nil }
    }

    @Test func hasThePageShareItsDrafts() async throws {
        let page = try await open()
        try await page.run(
            """
            var heard = [];
            addEventListener("storage", (event) => heard.push(event.key, event.newValue));
            __bbVisionBox.setDraft("\(Self.key)", '{"text":"One"}');
            """)
        #expect(
            try await page.run("result = heard.join() + localStorage.getItem('\(Self.key)')")
                == #"\#(Self.key),{"text":"One"}{"text":"One"}"#)
        #expect(try await page.run("result = __bbVisionBox.draft('\(Self.key)')") == #"{"text":"One"}"#)

        // The page keeps the same again, which is nothing new.
        try await page.run(
            #"localStorage.setItem("\#(Self.key)", '{"attachments":[],"text":"One"}')"#)
        try await page.run(#"localStorage.setItem("\#(Self.key)", '{"text":"One, two"}')"#)
        #expect(try await page.report(draft) == #"{"text":"One, two"}"#)
        #expect(page.messages.count { draft($0) != nil } == 1)
        try await page.run(#"localStorage.removeItem("\#(Self.key)")"#)
        _ = try await page.report(draft) { $0 == nil }
    }

    /// The page may keep a draft a moment after the app has sent it.
    @Test func doesNotBringBackWhatWasSent() async throws {
        let page = try await open()
        try await page.run(
            """
            __bbVisionBox.setDraft("\(Self.key)", '{"text":"One"}');
            __bbVisionBox.setDraft("\(Self.key)", null);
            localStorage.setItem("\(Self.key)", '{"text":"One"}');
            """)
        try await Task.sleep(for: .milliseconds(200))
        #expect(!page.messages.contains { draft($0) != nil })
        #expect(try await page.run("result = localStorage.getItem('\(Self.key)')") == "null")
    }

    @Test func passesShortcutsOn() async throws {
        let page = try await open()
        try await page.run(
            """
            var keys = [];
            addEventListener("keydown", (event) => keys.push(event.key + event.metaKey + event.code));
            __bbVisionBox.key("k", { metaKey: true });
            """)
        #expect(try await page.run("result = keys.join()") == "ktrueKeyK")
    }
}
