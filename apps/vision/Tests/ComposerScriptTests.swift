import Foundation
import Testing

@testable import BBVision

/// Runs composer.js over a box marked up as bb's is, with just enough of an
/// editor to read from.
@MainActor
struct ComposerScriptTests {
    private static let box = """
        <div data-app-composer-role="primary">
          <form data-promptbox onsubmit="log.push('submit'); return false">
            <div data-promptbox-layout><div data-promptbox-main>
              <div data-promptbox-input-region>
                <div class="ProseMirror" contenteditable data-placeholder="Ask anything"></div>
              </div>
              <div data-promptbox-action-row><div data-promptbox-expanded-only>
                <div data-promptbox-standard-actions>
                  <button type="button" aria-label="Prompt actions" onclick="log.push('add')">+</button>
                  <button type="button" aria-label="Model" aria-haspopup="dialog">Fable</button>
                  <button type="button" aria-label="Start voice input"><i data-icon="Mic"></i></button>
                  <button data-promptbox-submit-action aria-label="Submit (Enter)">↑</button>
                </div>
              </div></div>
            </div></div>
          </form>
        </div>
        <script>
          var log = [], listeners = [];
          var text = (text) => ({ isText: true, text, nodeSize: text.length, type: { name: "text" } });
          var leaf = (name) => ({ type: { name }, nodeSize: 1, attrs: {}, toJSON: () => ({ type: name }) });
          var block = (name, children) => {
            var size = children.reduce((sum, child) => sum + child.nodeSize, 0);
            var forEach = (visit) =>
              children.reduce((at, child) => (visit(child, at), at + child.nodeSize), 0);
            return { type: { name }, nodeSize: size + 2, content: { size }, forEach };
          };
          var dom = document.querySelector(".ProseMirror");
          var editor = {
            isEditable: true,
            view: { dom, nodeDOM: () => ({ textContent: "@read.md" }) },
            state: { doc: block("doc", [block("paragraph", [])]), selection: { from: 1, to: 1 } },
            on: (name, listener) => listeners.push(listener),
            off: () => {},
            commands: {
              setTextSelection: ({ from, to }) => {
                log.push(from + "-" + to);
                editor.state = { doc: editor.state.doc, selection: { from, to } };
              },
            },
          };
          dom.editor = editor;
          function write(blocks, from, to) {
            editor.state = { doc: block("doc", blocks), selection: { from, to } };
            listeners.forEach((listener) => listener({ editor, transaction: { docChanged: true } }));
          }
        </script>
        """

    private func state(_ message: PageMessage) -> PageComposer.State?? {
        if case .composer(let state) = message { state } else { nil }
    }

    private func draft(_ message: PageMessage) -> PageComposer.Draft? {
        if case .draft(let draft) = message { draft } else { nil }
    }

    /// The box as it is while an agent waits for an answer.
    private static func asked(_ banner: String) -> String {
        """
        <style>@layer base { [hidden] { display: none !important } }</style>
        """
            + box.replacing("<form", with: """
                <div><section data-testid="\(banner)">May I?</section></div>
                <div><div data-follow-up-composer hidden><form
                """
            ).replacing("</form>", with: "</form></div></div>")
    }

    @Test func givesItsPlaceToAnAgentsQuestion() async throws {
        let page = try await ScriptedPage(Self.asked("approval-banner"), scripts: "composer")
        try await Task.sleep(for: .milliseconds(200))
        #expect(!page.messages.contains { state($0) != nil })
        func banner() async throws -> String? {
            try await page.run(
                "result = getComputedStyle(document.querySelector('section')).display")
        }
        #expect(try await banner() == "block")
        try await page.run("__bbVisionComposer.takeAsks(true)")
        _ = try await page.report(state) { $0 != nil }
        #expect(try await banner() == "none")

        // Once it's answered the page shows its box again by itself.
        try await page.run(
            """
            document.querySelector("section").remove();
            document.querySelector("[data-follow-up-composer]").hidden = false;
            """)
        try await page.run("__bbVisionComposer.takeAsks(false)")
        let isPlain = try await page.run(
            "result = document.querySelector('[data-follow-up-composer]').style.display === ''")
        #expect(isPlain == "true")
    }

    @Test func tellsOfTheWorkOnlyBesideItsOwnBox() async throws {
        let cards = """
            <div><div data-prompt-stack-peek></div><section aria-label="Workflows">Two</section></div>
            <section aria-label="To-do list">1/2</section>
            <section aria-label="Background commands">Serve</section>
            <section aria-label="Thread history">Kept</section>
            """
        let page = try await ScriptedPage(
            Self.box.replacing("<form", with: cards + "<form"), scripts: "toolbar", "composer")
        _ = try await page.report(state) { $0 != nil }
        let shown = """
            result = Array.from(document.querySelectorAll("section"))
              .filter((card) => card.getClientRects().length > 0)
              .map((card) => card.getAttribute("aria-label")).join();
            """
        #expect(
            try await page.run(shown) == "Workflows,To-do list,Background commands,Thread history")
        #expect(
            try await page.run("__bbVisionComposer.takeWork(true);" + shown) == "Thread history")

        // Without the app's box there's nowhere for the app to show it.
        try await page.run(
            """
            var notice = document.createElement("div");
            notice.textContent = "Sends to another machine";
            document.querySelector("[data-promptbox-main]").prepend(notice);
            """)
        _ = try await page.report(state) { $0 == nil }
        #expect(
            try await page.run(shown) == "Workflows,To-do list,Background commands,Thread history")
    }

    @Test func leavesAPluginsQuestionToThePage() async throws {
        let page = try await ScriptedPage(Self.asked("plugin-request-banner"), scripts: "composer")
        try await page.run("__bbVisionComposer.takeAsks(true)")
        try await Task.sleep(for: .milliseconds(200))
        #expect(!page.messages.contains { state($0) != nil })
        let display = "result = getComputedStyle(document.querySelector('section')).display"
        #expect(try await page.run(display) == "block")

        // With a form of its own for it, the app shows that instead.
        try await page.run("__bbVisionComposer.takeAsks(true, true)")
        _ = try await page.report(state) { $0 != nil }
        #expect(try await page.run(display) == "none")

        // The page has the form a little longer than the app has the question.
        #expect(
            try await page.run("__bbVisionComposer.takeAsks(true, false);" + display) == "none")
        _ = try await page.report(state) { $0 == nil }
        #expect(try await page.run(display) == "block")
    }

    @Test func tellsAFreshPageHasNoBox() async throws {
        let page = try await ScriptedPage(Self.asked("plugin-request-banner"), scripts: "composer")
        _ = try await page.report(state) { $0 == nil }
    }

    @Test func describesTheBoxAndHidesIt() async throws {
        let page = try await ScriptedPage(Self.box, scripts: "toolbar", "composer")
        let box = try #require(try await page.report(state))
        #expect(box.placeholder == "Ask anything")
        #expect(box.isCompact)
        #expect(!box.isCollapsed)
        #expect(!box.isCovered)
        #expect(box.controls.map(\.kind) == [.add, .other, .voice])
        #expect(box.controls.map(\.title) == ["Prompt actions", "Model", "Start voice input"])
        #expect(box.controls[1].label == "Fable")
        #expect(box.controls[1].isMenu && box.controls[1].opensPanel)
        #expect(box.submit.kind == .send)
        #expect(box.submit.title == "Submit")

        let shown = try await page.run(
            """
            __bbVisionComposer.setHeight(123);
            var input = document.querySelector("[data-promptbox-input-region]");
            result = [
              document.querySelector("form").getBoundingClientRect().height,
              getComputedStyle(input).opacity, input.getAttribute("aria-hidden"),
            ].join();
            """)
        #expect(shown == "123,0,true")
        _ = try await page.report(state) { $0?.frame.height == 123 }

        let pressed = try await page.run(
            """
            __bbVisionComposer.press("\(box.controls[0].id)", 20); __bbVisionComposer.submit();
            result = log.join();
            """)
        #expect(pressed == "add,submit")

        // Menus open above the box, wherever what stands on it begins.
        try await page.run(
            """
            document.querySelector("form").style.marginTop = "300px";
            // bb's buttons ease every move, and a menu closes once its button is out of sight.
            document.querySelector("[aria-label='Prompt actions']").style.cssText =
              "transition: transform 1s";
            """)
        let aim = """
            __bbVisionComposer.press("\(box.controls[0].id)", 20);
            var form = document.querySelector("form");
            var button = document.querySelector("[data-promptbox-action-row] button");
            result = Math.round(
              button.getBoundingClientRect().top - form.getBoundingClientRect().top);
            """
        #expect(try await page.run("__bbVisionComposer.setHeight(123, 0);" + aim) == "0")
        #expect(try await page.run("__bbVisionComposer.setHeight(175, 52);" + aim) == "52")
    }

    @Test func tellsWhatIsAboveTheText() async throws {
        let strips = """
            <input type="file" style="display: none">
            <div><div><i data-icon="MessageSquarePlus"><svg></svg></i><span>Handoff to new thread</span>
              <button type="button" aria-label="Exit handoff" onclick="log.push('exit')"><svg></svg></button></div></div>
            <div data-promptbox-failed-voice-recordings>
              <div role="group" aria-label="Voice input failed"><i data-icon="Mic"><svg></svg></i>
                <p><span>Voice input failed</span><span>&nbsp;· Timed out</span></p>
                <button type="button" aria-label="Discard recording"><svg></svg></button>
                <button type="button">Retry</button></div>
              <div role="group" aria-label="Voice input failed"><p>Another</p></div>
            </div>
            <div data-promptbox-layout>
            """
        let page = try await ScriptedPage(
            Self.box.replacing("<div data-promptbox-layout>", with: strips),
            scripts: "toolbar", "composer")
        let box = try #require(try await page.report(state) { $0 != nil })
        #expect(
            box.notices.map(\.says.title) == [
                "Handoff to new thread", "Voice input failed · Timed out", "Another",
            ])
        #expect(box.notices.map(\.says.icon) == ["MessageSquarePlus", "Mic", nil])
        #expect(
            box.notices.map { $0.controls.map(\.title) } == [
                ["Exit handoff"], ["Discard recording", "Retry"], [],
            ])
        let exit = try await page.run(
            """
            __bbVisionComposer.press("\(box.notices[0].controls[0].id)", 20); result = log.join();
            """)
        #expect(exit == "exit")
    }

    @Test func handsOverWhatThePageSuggests() async throws {
        let popup = """
            <div data-promptbox-typeahead-menu class="bottom-full"><div><div><div>
              <div><div><span><span>Threads</span><span role="status"></span></span>
                <button type="button" aria-label="Close suggestions">x</button></div>
                <div>
                  <button type="button" class="hover:bg-state-hover" onmousedown="log.push('first')"><div>
                    <svg data-icon="UserRound"></svg><span>Fix the build</span><span>Docs</span>
                    <span><span>child <i>thread</i></span></span></div></button>
                  <button type="button" class="bg-state-active" onmousedown="log.push('second')"><div>
                    <svg data-icon="UserRound"></svg><span>Ship it</span></div></button>
                </div></div>
            </div></div></div></div><div data-promptbox-action-row>
            """
        let page = try await ScriptedPage(
            Self.box.replacing("<div data-promptbox-action-row>", with: popup),
            scripts: "toolbar", "composer")
        let box = try #require(try await page.report(state) { $0?.suggestions != nil })
        let suggestions = try #require(box.suggestions)
        #expect(!suggestions.isBelow && !suggestions.isError && suggestions.note == nil)
        #expect(suggestions.groups.map(\.title) == ["Threads"])
        let items = suggestions.groups[0].items
        #expect(items.map(\.title) == ["Fix the build", "Ship it"])
        #expect(items.map(\.label) == ["Docs · child · thread", nil])
        #expect(items.map(\.icon) == ["UserRound", "UserRound"])
        #expect(suggestions.current == items[1])
        #expect(
            try await page.run(
                """
                __bbVisionComposer.suggest("\(items[0].id)");
                var list = document.querySelector("[data-promptbox-typeahead-menu]");
                result = [log.join(), getComputedStyle(list).opacity].join();
                """) == "first,0")

        try await page.run(
            """
            list.innerHTML = '<div><div><div class="text-destructive"><div>Failed to load</div></div></div></div>';
            """)
        let failed = try await page.report(state) { $0?.suggestions?.note != nil }
        #expect(failed?.suggestions?.note == "Failed to load")
        #expect(failed?.suggestions?.isError == true)

        // One a plugin makes stays the page's.
        try await page.run("list.setAttribute('role', 'dialog'); list.append('x')")
        _ = try await page.report(state) { $0?.isSuggesting == true && $0?.suggestions == nil }
        #expect(try await page.run("result = getComputedStyle(list).opacity") == "1")
    }

    @Test func tellsWhatTheLineUnderTheBoxHas() async throws {
        let footer = """
            <style>.shy { max-height: 0; overflow: hidden }</style>
            <div data-new-thread-footer style="overflow: hidden">
              <div><div>
                <div title="Project: demo-app"><span><i data-icon="Folder"><svg></svg></i>
                  <span class="sr-only">Project: </span><span>demo-app</span></span></div>
                <button type="button" aria-label="Branch"><span>main</span></button>
              </div></div>
              <div>
                <button type="button" aria-label="Permission mode" aria-haspopup="menu"
                  onclick="log.push('mode')">Accept Edits</button>
                <button type="button" aria-label="Context window 42% used"></button>
              </div>
            </div>
            """
        let page = try await ScriptedPage(
            Self.box.replacing("</form>", with: "</form>" + footer), scripts: "toolbar", "composer")
        let box = try #require(try await page.report(state) { $0?.footer != nil })
        let line = try #require(box.footer)
        #expect(line.leading.map(\.kind) == [.label, .other])
        #expect(line.leading.map(\.title) == ["demo-app", "Branch"])
        #expect(line.leading.map(\.icon) == ["Folder", nil])
        #expect(line.trailing.map(\.kind) == [.other, .context])
        #expect(line.trailing.map(\.isMenu) == [true, false])
        #expect(line.trailing.map(\.label) == ["Accept Edits", nil])
        #expect(line.trailing.map(\.percent) == [nil, 42])

        // The app's line is part of the box, and the page's lies there, unseen.
        let place = try await page.run(
            """
            __bbVisionComposer.setHeight(150);
            var line = document.querySelector("[data-new-thread-footer]");
            var bottom = (element) => Math.round(element.getBoundingClientRect().bottom);
            result = [
              getComputedStyle(line).opacity, line.getAttribute("aria-hidden"),
              bottom(line) - bottom(document.querySelector("form")),
            ].join();
            """)
        #expect(place == "0,true,0")
        #expect(
            try await page.run(
                """
                __bbVisionComposer.press("\(line.trailing[0].id)", 20); result = log.join();
                """) == "mode")

        // On a phone it goes away once the box closes.
        try await page.run("line.className = 'shy'; line.setAttribute('data-state', 'closed');")
        _ = try await page.report(state) { $0 != nil && $0?.footer == nil }
        try await page.run("line.className = ''; line.setAttribute('data-state', 'open');")
        _ = try await page.report(state) { $0?.footer != nil }
        // What the app has nothing for stays with the page.
        try await page.run("line.append(document.createElement('select'));")
        _ = try await page.report(state) { $0 != nil && $0?.footer == nil }
        #expect(try await page.run("result = getComputedStyle(line).opacity") == "1")
    }

    @Test func goesOnAtTheEndOfADraft() async throws {
        let kept = """
            <script>editor.state.doc = block("doc", [block("paragraph", [text("One two")])]);</script>
            """
        let page = try await ScriptedPage(Self.box + kept, scripts: "toolbar", "composer")
        let draft = try await page.report(draft)
        #expect(draft.parts == [.text("One two")])
        #expect(draft.from == 7)
        #expect(draft.to == 7)
    }

    @Test func givesTheTextAsItIsSent() async throws {
        let page = try await ScriptedPage(Self.box, scripts: "toolbar", "composer")
        #expect(try await page.report(draft).parts == [])
        try await page.run(
            """
            write([
              block("paragraph", [text("One"), leaf("hardBreak"), text("two "), leaf("mention"), text("!")]),
              block("blockquote", [block("paragraph", [text("quoted")])]),
              block("paragraph", [text("end")]),
            ], 11, 11);
            """)
        let draft = try await page.report(draft) { !$0.parts.isEmpty }
        #expect(
            draft.parts == [
                .text("One\ntwo "), .mention(json: #"{"type":"mention"}"#, label: "@read.md"),
                .text("!\n> quoted\n\nend"),
            ])
        // After the exclamation mark: the mention counts as one.
        #expect(draft.from == 10)
        #expect(draft.to == 10)

        // The app counts as it shows it, the page in its own places.
        let selected = try await page.run(
            "log.length = 0; __bbVisionComposer.select(0, 9); result = log.join();")
        #expect(selected == "1-10")
    }

    @Test func leavesABoxWithMoreInItToThePage() async throws {
        let page = try await ScriptedPage(Self.box, scripts: "toolbar", "composer")
        #expect(try await page.report(state) != nil)
        try await page.run(
            """
            var notice = document.createElement("div");
            notice.textContent = "Sends to another machine";
            document.querySelector("[data-promptbox-main]").prepend(notice);
            """)
        _ = try await page.report(state) { $0 == nil }
        let isShown = try await page.run(
            """
            var input = document.querySelector("[data-promptbox-input-region]");
            result = [getComputedStyle(input).opacity, input.getAttribute("aria-hidden")].join();
            """)
        #expect(isShown == "1,")
    }

    @Test func goesWithThePagesBoxHoweverBusyThePageIs() async throws {
        let page = try await ScriptedPage(Self.box, scripts: "toolbar", "composer")
        _ = try await page.report(state) { $0 != nil }
        try await page.run(
            """
            setInterval(() => document.body.toggleAttribute("hidden"), 100);
            document.querySelector("[data-app-composer-role]").remove();
            """)
        _ = try await page.report(state) { $0 == nil }
    }

    @Test func keepsOutOfTheWayOfWhatOpensOverIt() async throws {
        let page = try await ScriptedPage(Self.box, scripts: "toolbar", "composer")
        _ = try await page.report(state) { $0?.isCovered == false }
        try await page.run(
            """
            var sheet = document.createElement("div");
            sheet.style = "position: fixed; inset: 0; background: white";
            document.body.append(sheet);
            """)
        _ = try await page.report(state) { $0?.isCovered == true }
        try await page.run("sheet.remove();")
        _ = try await page.report(state) { $0?.isCovered == false }
    }
}
