import Foundation
import Testing

@testable import BBVision

@MainActor
struct DialogScriptTests {
    /// Dialogs as bb builds them, in a wide window and on a phone.
    private static func page(_ contents: String) -> String {
        """
        <style>
        .sr-only { position: absolute; width: 1px }
        [data-persistent-drawer-content] { position: fixed; bottom: 0 }
        </style>
        <template id="contents">\(contents)</template>
        <script>
        var log = [];
        document.addEventListener("keydown", (event) => { if (event.key === "Escape") leave(); });
        document.addEventListener("submit", (event) => {
          event.preventDefault();
          log.push("submit:" + event.target.querySelector("input").value);
        });
        function leave() {
          log.push("escape");
          document.querySelectorAll("[role=dialog], .shade").forEach((part) => part.remove());
        }
        function appear() {
          const holder = document.createElement("div");
          holder.innerHTML = `<div class="shade" data-state="open"></div>
            <div role="dialog" id="radix-1" data-state="open" aria-labelledby="t" aria-describedby="m">
            <button><svg data-icon="X"></svg><span class="sr-only">Close</span></button></div>`;
          holder.lastElementChild.prepend(document.getElementById("contents").content.cloneNode(true));
          document.body.append(...holder.children);
        }
        function rise() {
          document.body.insertAdjacentHTML("beforeend",
            `<div data-persistent-drawer-backdrop data-state="open"></div>
             <div role="dialog" data-persistent-drawer-content data-state="open"
               aria-labelledby="t" aria-describedby="m">
               <div data-responsive-drawer-placeholder>…</div></div>`);
          setTimeout(() => {
            document.querySelector("[data-responsive-drawer-placeholder]").replaceWith(
              document.getElementById("contents").content.cloneNode(true));
          }, 100);
        }
        </script>
        """
    }

    private static let rename = """
        <div><h2 id="t">Rename thread</h2><p id="m">Choose a new <b>name</b>.</p></div>
        <form><div><input aria-label="Thread name" value="Old"></div>
          <div><button type="submit">Rename thread</button></div></form>
        """

    private func dialog(_ message: PageMessage) -> PageDialog?? {
        if case .dialog(let dialog) = message { .some(dialog) } else { nil }
    }

    private func opened(_ page: ScriptedPage) async throws -> PageDialog {
        try #require(try await page.report(dialog) { $0 != nil })
    }

    private static let opacity = """
        result = getComputedStyle(document.querySelector("[role=dialog]")).opacity;
        """

    @Test(arguments: ["appear", "rise"])
    func readsAndAnswersOne(how: String) async throws {
        let page = try await ScriptedPage(Self.page(Self.rename), scripts: "toolbar", "dialogs")
        try await page.run("\(how)();")
        let asked = try await opened(page)
        #expect(asked.title == "Rename thread")
        #expect(asked.message == "Choose a new name.")
        #expect(asked.items.count == 1)
        #expect(asked.field?.title == "Thread name")
        #expect(asked.field?.value == "Old")
        #expect(asked.actions.map(\.title) == ["Rename thread"])
        #expect(asked.fitsAlert)
        #expect(try await page.run(Self.opacity) == "0")

        let field = try #require(asked.field)
        let main = try #require(asked.main)
        try await page.run("__bbVisionDialogs.press('\(main.id)', { '\(field.id)': 'New' });")
        #expect(try await soon { try await page.run("result = log.join();") == "submit:New" })

        try await page.run("__bbVisionDialogs.dismiss('\(asked.id)');")
        _ = try await page.report(dialog) { $0 == nil }
        #expect(try await page.run("result = log.pop();") == "escape")
    }

    /// On a phone the list of models is in a sheet as well, and has nothing in it
    /// that a dialog couldn't have once it shows how hard a model can think.
    @Test func leavesASheetToTheMenuThatHasIt() async throws {
        let levels = """
            <h2 id="t">Reasoning</h2>
            <div><button aria-label="Back to models">Reasoning</button>
              <button role="radio" aria-checked="true">High</button>
              <div class="model-picker-body" hidden></div></div>
            """
        let page = try await ScriptedPage(
            Self.page(levels), scripts: "menus", "toolbar", "dialogs")
        try await page.run("rise();")
        #expect(try await soon { try await page.run(Self.opacity) == "0" })
        try await Task.sleep(for: .milliseconds(500))
        #expect(page.messages.isEmpty)
        #expect(try await page.run(Self.opacity) == "0")

        try await page.run("__bbVisionMenus.reveal(1);")
        #expect(try await opened(page).title == "Reasoning")
    }

    @Test func readsEveryKindOfControl() async throws {
        let page = try await ScriptedPage(
            Self.page(
                """
                <h2 id="t">Change send time</h2>
                <form>
                  <label for="when">When</label>
                  <button type="button" role="combobox" id="when" aria-expanded="false">Tomorrow</button>
                  <select aria-hidden="true" onchange="log.push(this.value)">
                    <option value="a">Tonight</option><option value="b" selected>Tomorrow</option></select>
                  <div><label for="day">Date</label><input id="day" type="date" value="2030-01-02" min="2030-01-01"></div>
                  <div><label for="keep">Keep the draft</label>
                    <button type="button" role="switch" id="keep" aria-checked="true"></button></div>
                  <button type="button" aria-label="Machine" aria-haspopup="menu"><span>Laptop</span><svg></svg></button>
                  <ul><li><button type="button"><svg data-icon="Folder"></svg><span>docs</span></button></li></ul>
                  <div><p>Sends tomorrow</p><p>in your time zone</p></div>
                  <p role="alert">That's in the past.</p>
                  <div><button type="button">Remove send time</button>
                    <button type="button">Cancel</button>
                    <button type="submit" disabled>Save</button></div>
                </form>
                """), scripts: "toolbar", "dialogs")
        try await page.run("appear();")
        let asked = try await opened(page)
        #expect(
            asked.items.map(\.kind) == [
                .choice, .text, .toggle, .button, .row, .words, .words, .words,
            ])
        #expect(
            asked.items.map(\.title) == [
                "When", "Date", "Keep the draft", "Machine", "docs", "Sends tomorrow",
                "in your time zone", "That's in the past.",
            ])
        #expect(asked.items[0].value == "b")
        #expect(asked.items[0].options?.map(\.title) == ["Tonight", "Tomorrow"])
        #expect(asked.items[1].input == "date" && asked.items[1].min == "2030-01-01")
        #expect(asked.items[2].isOn == true)
        #expect(asked.items[3].opensMenu == true && asked.items[3].value == "Laptop")
        #expect(asked.items[4].icon == "Folder")
        #expect(asked.hasError)
        #expect(asked.actions.map(\.title) == ["Remove send time", "Cancel", "Save"])
        #expect(asked.main?.title == "Save" && asked.main?.isDisabled == true)
        #expect(asked.cancel?.title == "Cancel")
        #expect(!asked.fitsAlert)

        try await page.run("__bbVisionDialogs.type('\(asked.items[0].id)', 'a');")
        #expect(try await page.run("result = log.join();") == "a")
    }

    /// What the app has no counterpart for is the page's to show.
    @Test(
        arguments: [
            "<canvas width='10' height='10'></canvas>", "<div role='tab'>One</div>",
            "<div contenteditable='true'>Text</div>",
            "<button aria-haspopup='dialog'>More</button>",
        ])
    func leavesOneItCantRead(contents: String) async throws {
        let page = try await ScriptedPage(
            Self.page(Self.rename + contents), scripts: "toolbar", "dialogs")
        try await page.run("appear();")
        try await Task.sleep(for: .milliseconds(200))
        #expect(!page.messages.contains { dialog($0) != nil })
        #expect(try await page.run(Self.opacity) == "1")
    }

    @Test func listsFoldersWithTheirPath() async throws {
        let page = try await ScriptedPage(
            Self.page(
                """
                <h2 id="t">Add project</h2>
                <form><div>
                  <div><button type="button" aria-label="Go to parent folder"><svg data-icon="ArrowUp"></svg></button>
                    <div><span><button type="button">/</button></span><span><button type="button">home</button></span></div>
                    <button type="button" aria-label="New folder"><svg data-icon="FolderPlus"></svg></button></div>
                  <ul style="height: 56px"><li><button type="button">notes</button></li></ul></div>
                  <p><span>Project name:</span> <span>home</span></p>
                  <div><button type="submit">Add project</button></div></form>
                """), scripts: "toolbar", "dialogs")
        try await page.run("appear();")
        let asked = try await opened(page)
        #expect(asked.items.map(\.kind) == [.path, .row, .words])
        #expect(asked.items[0].up?.map(\.title) == ["Go to parent folder"])
        #expect(asked.items[0].crumbs?.map(\.title) == ["/", "home"])
        #expect(asked.items[0].actions?.map(\.title) == ["New folder"])
        #expect(asked.items[2].title == "Project name: home")
    }
}
