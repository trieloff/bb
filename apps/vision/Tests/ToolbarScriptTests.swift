import Foundation
import Testing

@testable import BBVision

/// Runs toolbar.js under a header marked up as bb's is.
@MainActor
struct ToolbarScriptTests {
    private static let header = """
        <button data-sidebar="trigger" aria-label="Toggle sidebar"></button>
        <ul><li>Another thread
          <button aria-label="Thread actions" onclick="log.push('another')"></button></li></ul>
        <header><div data-testid="app-page-header-content-row">
          <div>
            <span>Add a <b>dark mode</b> toggle</span>
            <button aria-label="Thread actions" onclick="log.push('menu')"><i>…</i></button>
          </div>
          <div id="actions">
            <button aria-label="Commit (⌘S)" onclick="log.push('commit')"><i data-icon="GitCommit"></i></button>
            <button id="panel" aria-label="Show right panel (⌘B)" aria-expanded="false"
              onclick="this.setAttribute('aria-expanded', 'true')"></button>
          </div>
        </div></header>
        <script>var log = [];</script>
        """

    private static let thread = """
        <script>history.replaceState(null, "", "/threads/thr_one");</script>
        """

    private func items(_ message: PageMessage) -> [PageToolbar.Item]? {
        if case .items(let items) = message { items } else { nil }
    }

    private func header(_ message: PageMessage) -> PageToolbar.Header? {
        if case .header(let header) = message { header } else { nil }
    }

    @Test func offersThePluginsButtons() async throws {
        let page = try await ScriptedPage(Self.header, scripts: "toolbar")
        try await page.run(
            """
            var bar = bb.native.toolbar;
            var remove = bar.set("voice", { title: "Talk", onSelect: (choice) => log.push(choice) });
            bar.set("voice", {
              title: "Mute", symbol: "mic.fill", isOn: true,
              menu: [{ id: "stop", title: "Hang up", isDestructive: true }, { title: "Has no id" }],
              onSelect: (choice) => log.push(choice),
            });
            """)
        let item = try #require(
            try await page.report(items) { $0.first?.title == "Mute" }.first)
        #expect(item.id == "voice")
        #expect(item.image == "mic.fill")
        #expect(item.isOn)
        #expect(item.menu?.map(\.id) == ["stop"])
        #expect(item.menu?.first?.isDestructive == true)

        let chosen = try await page.run(
            """
            __bbVisionToolbar.run("voice", null); __bbVisionToolbar.run("voice", "stop");
            result = JSON.stringify(log);
            """)
        #expect(chosen == #"[null,"stop"]"#)

        try await page.run(#"bar.setLevel("voice", 0.52); bar.setLevel("nobody", 1);"#)
        try await page.wait { page.messages.contains(.level(id: "voice", level: 0.5)) }

        // As a plugin does that takes its button away before each change.
        // The header may be told of late, which says nothing about the button.
        func told() -> Int { page.messages.count { items($0) != nil } }
        let count = told()
        try await page.run(
            #"var take = bar.set("voice", { title: "A" }); take(); bar.set("voice", { title: "B" });"#)
        _ = try await page.report(items) { $0.first?.title == "B" }
        #expect(told() == count + 1, "The button flickers")

        // What the button was before is replaced already, and can't be removed.
        try await page.run("remove();")
        try await page.run(#"bar.set("other", { title: "Other" });"#)
        #expect(try await page.report(items) { $0.count == 2 }.map(\.id) == ["voice", "other"])
        #expect(
            try await page.run(
                "try { bar.set('x', {}); } catch (error) { result = error.name; }")
                == "TypeError")
    }

    @Test func readsAndTakesTheHeader() async throws {
        let page = try await ScriptedPage(Self.thread + Self.header, scripts: "toolbar")
        let first = try await page.report(header)
        #expect(first.title == "Add a dark mode toggle")
        #expect(first.isSimple)
        #expect(first.hasMenu)
        #expect(first.panel == .init(isOpen: false))
        #expect(first.items.map(\.title) == ["Commit"])

        try await page.run("__bbVisionToolbar.togglePanel();")
        #expect(try await page.report(header) { $0.panel?.isOpen == true }.items == first.items)
        #expect(
            try await page.run(
                """
                __bbVisionToolbar.openMenu("thr_one");
                __bbVisionToolbar.pressHeader("\(first.items[0].id)");
                result = log.join();
                """) == "menu,commit")

        let seen = """
            result = ["[data-sidebar=trigger]", "#panel", "header"]
              .map((name) => getComputedStyle(document.querySelector(name)).visibility).join();
            """
        #expect(try await page.run(seen) == "visible,visible,visible")
        #expect(
            try await page.run(#"__bbVisionToolbar.take(["list", "panel"]);"# + seen)
                == "hidden,hidden,visible")
        #expect(
            try await page.run(#"__bbVisionToolbar.take(["header"]);"# + seen)
                == "visible,hidden,hidden")
        // A name is typed in the header, so it has to come back for that.
        #expect(
            try await page.run(
                #"document.querySelector("span").innerHTML = "<input>";"# + seen)
                == "visible,visible,visible")
    }

    /// The page takes a moment to get to a thread chosen in the app's list.
    @Test func waitsForTheThreadBeforeItOpensTheMenu() async throws {
        let page = try await ScriptedPage(Self.thread + Self.header, scripts: "toolbar")
        _ = try await page.report(header)
        // It gives up after a few seconds, which can pass on a busy Mac before the thread is there.
        try await page.run("performance.now = () => 0;")
        try await page.run(#"__bbVisionToolbar.openMenu("thr_two");"#)
        try await Task.sleep(for: .milliseconds(120))
        #expect(try await page.run("result = log.join();") == "")
        try await page.run(#"history.replaceState(null, "", "/threads/thr_two");"#)
        // WebKit is in no hurry with a page nobody sees.
        for _ in 0..<300 where try await page.run("result = log.join();") != "menu" {
            try await Task.sleep(for: .milliseconds(100))
        }
        #expect(try await page.run("result = log.join();") == "menu")
    }

    /// The app lists the sections itself, so the way up isn't needed.
    @Test func namesASectionOfTheSettings() async throws {
        let page = try await ScriptedPage(
            """
            <script>history.replaceState(null, "", "/settings/appearance");</script>
            <header><div data-testid="app-page-header-content-row"><div>
              <nav aria-label="Breadcrumb"><a href="/settings">Settings</a>
                <span aria-current="page">Appearance</span></nav>
            </div></div></header>
            """, scripts: "toolbar")
        let settings = try await page.report(header) { $0.title == "Appearance" }
        #expect(settings.isSimple)

        try await page.run(
            """
            history.replaceState(null, "", "/plugins/github");
            document.querySelector("span").textContent = "GitHub";
            """)
        #expect(try await page.report(header) { $0.title == "GitHub" }.isSimple == false)
    }

    /// The row above the message box, which plugins and the page share.
    private static let context = """
        <section aria-label="Thread context before sending">
          <span role="group" aria-label="Open decisions" class="open">
            <span data-bb-plugin="decisions">Decision 1 question</span>
          </span>
          <span role="group" aria-label="Parent thread" class="other">Part of Release</span>
          <div data-bb-plugin="decisions" class="details"></div>
        </section>
        """

    @Test func givesTheThreadsCardToTheApp() async throws {
        let page = try await ScriptedPage(Self.context, scripts: "toolbar")
        func cards() -> Int { page.messages.count { $0 == .card } }
        try await page.wait { cards() == 1 }

        let seen = """
            result = ["section", ".open", ".other", ".details"]
              .map((name) => document.querySelector(name).getClientRects().length > 0).join();
            """
        #expect(try await page.run(seen) == "true,true,true,true")
        #expect(
            try await page.run(#"__bbVisionToolbar.take(["card"]);"# + seen)
                == "true,false,true,false")
        // Nothing else is in the row, so it would be an empty frame.
        #expect(
            try await page.run(#"document.querySelector(".other").remove();"# + "result = document.querySelector('section').getClientRects().length;")
                == "0")

        // Out of sight, the page still says when to look again.
        try await page.run(
            "document.querySelector('[data-bb-plugin]').textContent = 'Decision 2 questions';")
        try await page.wait { cards() == 2 }
    }

    /// The app has the details of a thread in a place of its own.
    @Test(arguments: ["Thread context", "Pin thread context", "Unpin thread context"])
    func leavesOutThePagesCardAndItsButton(_ label: String) async throws {
        let page = try await ScriptedPage(
            Self.header + """
                <div data-page-scroll-viewport style="width: 1200px">
                  <div id="messages" style="padding-inline-end: 184px"></div></div>
                <div data-scroll-overlay><div data-thread-context-card>Changes</div></div>
                <script>document.getElementById("actions").insertAdjacentHTML("afterbegin",
                  '<button aria-label="\(label)">C</button><button aria-label="Star">S</button>')
                </script>
                """, scripts: "toolbar")
        let header = try await page.report(header) { $0.items.contains { $0.title == "Star" } }
        #expect(!header.items.contains { $0.title == label })
        #expect(
            try await page.run(
                "window.result = getComputedStyle(document.getElementById('messages')).paddingInlineEnd"
            ) == "0px")
        #expect(
            try await page.run(
                "window.result = getComputedStyle(document.querySelector('[data-thread-context-card]')).display"
            ) == "none")
    }

    @Test func leavesAHeaderWithMoreInItToThePage() async throws {
        let page = try await ScriptedPage(Self.header, scripts: "toolbar")
        #expect(try await page.report(header).isSimple)
        try await page.run(#"document.getElementById("actions").append("3 files changed");"#)
        _ = try await page.report(header) { !$0.isSimple }
    }
}
