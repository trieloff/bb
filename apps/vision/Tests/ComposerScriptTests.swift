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

    @Test func putsAFileTogether() async throws {
        let page = try await ScriptedPage(
            Self.box.replacing(
                "<form data-promptbox",
                with: """
                    <form data-promptbox onchange="picked = event.target.files[0]"
                    """
            ).replacing("</form>", with: "<input type=file hidden></form>"), scripts: "composer")
        let file = try await page.run(
            """
            __bbVisionComposer.addPiece("a", btoa("Mo"));
            __bbVisionComposer.addPiece("a", btoa("vie"));
            __bbVisionComposer.attach("a", "Screen.mov", "video/quicktime");
            result = [picked.name, picked.type, await picked.text()].join();
            """)
        #expect(file == "Screen.mov,video/quicktime,Movie")
    }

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
        #expect(!page.messages.contains { (state($0) ?? nil) != nil })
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
        #expect(!page.messages.contains { (state($0) ?? nil) != nil })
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
        // Dictation is the keyboard's.
        #expect(box.controls.map(\.kind) == [.add, .other])
        #expect(!box.isAway)
        #expect(box.controls.map(\.title) == ["Prompt actions", "Model"])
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

        // What the page has in its box may need more room than the app's. That
        // mustn't have the page scroll, or the app's box ends up too high.
        let scrolls = try await page.run(
            """
            var main = document.querySelector("[data-promptbox-main]");
            main.style.height = "5000px";
            result = document.scrollingElement.scrollHeight > 4000;
            main.style.height = "";
            """)
        #expect(scrolls == "false")

        let pressed = try await page.run(
            """
            __bbVisionComposer.press("\(box.controls[0].id)", 20);
            await __bbVisionComposer.submit();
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
                <button type="button" aria-label="Project: shop" aria-haspopup="dialog"
                  data-promptbox-project-control><span>shop</span></button>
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
        #expect(line.leading.map(\.kind) == [.label, .project, .other])
        #expect(line.leading.map(\.title) == ["demo-app", "Project: shop", "Branch"])
        #expect(line.leading.map(\.icon) == ["Folder", nil, nil])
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

    /// bb folds its box up while nobody writes, along with most of its buttons.
    @Test func keepsThePagesBoxUnfolded() async throws {
        let page = try await ScriptedPage(
            Self.box + """
                <script>
                  var row = document.querySelector("[data-promptbox-expanded-only]");
                  row.hidden = true;
                  document.querySelector("form").addEventListener("focusin", () => (row.hidden = false));
                </script>
                """, scripts: "toolbar", "composer")
        let box = try await page.report(state) { $0?.isCollapsed == false }
        #expect(box?.controls.count == 2)
    }

    @Test func namesTheModelAndTheWayToSend() async throws {
        let page = try await ScriptedPage(
            Self.box
                .replacing(
                    #"aria-label="Model" aria-haspopup="dialog">Fable<"#,
                    with: """
                        aria-label="Provider, model and reasoning (M)" aria-haspopup="dialog">\
                        <span>Fable</span><span data-promptbox-hide-compact style="display: none">High</span><
                        """)
                .replacing("Submit (Enter)", with: "Steer current run (Enter), ⌘Enter to queue"),
            scripts: "toolbar", "composer")
        let box = try #require(try await page.report(state) { $0?.submit.mode != nil })
        #expect(box.controls.first { $0.kind == .model }?.label == "Fable, High")
        #expect(box.submit.mode == .steer)
        try await page.run(
            """
            document.querySelector("[data-promptbox-submit-action]")
              .setAttribute("aria-label", "Queue follow-up (Enter), ⌘Enter to steer");
            """)
        _ = try await page.report(state) { $0?.submit.mode == .queue }

        // The other way is the page's own shortcut for it.
        let sent = try await page.run(
            """
            log.length = 0;
            dom.addEventListener("keydown", (event) => log.push(event.key + event.metaKey));
            __bbVisionComposer.submit(true);
            __bbVisionComposer.submit(false);
            await new Promise((done) => setTimeout(done, 200));
            result = log.join();
            """)
        #expect(sent == "Entertrue,submit")
    }

    @Test func leavesDictationToThePage() async throws {
        // With nothing written, the page has it in the place of its arrow.
        let page = try await ScriptedPage(
            Self.box.replacing(
                #"<button data-promptbox-submit-action aria-label="Submit (Enter)">↑</button>"#,
                with: """
                    <button type="button" data-promptbox-submit-action aria-label="Start voice input">\
                    <i data-icon="Mic"></i></button>
                    """),
            scripts: "toolbar", "composer")
        let box = try #require(try await page.report(state))
        #expect(box.submit.kind == .send && box.submit.isDisabled)

        try await page.run(
            "document.querySelector('form').setAttribute('data-promptbox-voice-active', '')")
        _ = try await page.report(state) { $0 == nil }
        #expect(
            try await page.run(
                "result = getComputedStyle(document.querySelector('[data-promptbox-input-region]')).opacity"
            ) == "1")
    }

    /// Between two threads the page has no box for a moment.
    @Test func keepsTheBoxOnTheWayToAnotherThread() async throws {
        let page = try await ScriptedPage(Self.box, scripts: "toolbar", "composer")
        _ = try await page.report(state) { $0 != nil }
        try await page.run(
            """
            var shell = document.querySelector("[data-app-composer-role]");
            history.pushState(null, "", "/threads/cedar");
            shell.remove();
            """)
        _ = try await page.report(state) { $0?.isAway == true }
        #expect(!page.messages.contains { state($0) == .some(.none) })
        // The page's own never shows, not even at first.
        #expect(
            try await page.run(
                """
                document.body.append(shell);
                var input = document.querySelector("[data-promptbox-input-region]");
                result = getComputedStyle(input).opacity;
                """) == "0")
        let next = try await page.report(state) { $0?.isAway == false }
        #expect(next?.path == "/threads/cedar")

        // Elsewhere there may be none at all.
        try await page.run("history.pushState(null, '', '/settings'); shell.remove();")
        _ = try await page.report(state) { $0 == nil }
    }

    /// The menu and the dialog are the page's, and neither is seen.
    @Test func hasThePageSendLater() async throws {
        let page = try await ScriptedPage(
            Self.box.replacing(
                "<button data-promptbox-submit-action",
                with: #"<button type="button" aria-label="Send options"></button><button data-promptbox-submit-action"#)
                + """
                    <script>
                      var key = "bb:scheduled-send:selection:v1", problem = "", isUnseen = [];
                      var seen = (element) => element && getComputedStyle(element).opacity !== "0";
                      document.querySelector("[aria-label='Send options']").onclick = () => {
                        document.body.insertAdjacentHTML("beforeend",
                          '<div data-radix-popper-content-wrapper=""><div role="menu" data-state="open">' +
                          '<div role="menuitem">Steer</div><div role="menuitem">Send later…</div></div></div>');
                        var menu = document.body.lastElementChild;
                        menu.lastElementChild.lastElementChild.onclick = () => {
                          isUnseen.push(!seen(menu));
                          menu.remove();
                          document.body.insertAdjacentHTML("beforeend",
                            '<div role="dialog" id="radix-1" data-state="open" aria-labelledby="later">' +
                            '<h2 id="later">Send later</h2><form onsubmit="return schedule()"><p role="alert"></p>' +
                            '<button type="button">Cancel</button><button type="submit">Schedule send</button></form></div>');
                          var dialog = document.body.lastElementChild;
                          dialog.querySelector("p").textContent = problem;
                          if (!problem) dialog.querySelector("p").remove();
                          dialog.querySelector("[type=submit]").disabled = problem !== "";
                          dialog.querySelector("[type=button]").onclick = () => dialog.remove();
                        };
                      };
                      function schedule() {
                        var dialog = document.getElementById("radix-1");
                        isUnseen.push(!seen(dialog));
                        log.push(localStorage.getItem(key));
                        dialog.remove();
                        return false;
                      }
                    </script>
                    """,
            scripts: "toolbar", "menus", "dialogs", "composer")
        _ = try await page.report(state) { $0?.submit.hasOptions == true }
        let sent = try await page.run(
            """
            localStorage.setItem(key, "mine");
            log.length = 0;
            var answer = await __bbVisionComposer.sendLater("2031-03-07", "09:05");
            result = [answer, log.join(), localStorage.getItem(key), isUnseen.join()].join(" | ");
            """)
        #expect(
            sent
                == #" | {"optionId":"custom","date":"2031-03-07","time":"09:05"} | mine | true,true"#)
        let failed = try await page.run(
            """
            problem = "That time has just passed.";
            result = await __bbVisionComposer.sendLater("2001-03-07", "09:05")
              + document.querySelectorAll("[role=dialog]").length;
            """)
        #expect(failed == "That time has just passed.0")
        #expect(
            !page.messages.contains {
                if case .dialog(let dialog) = $0 { dialog != nil } else { false }
            })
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

    @Test func noticesThatTheBoxMovedWithNothingElseTellingOfIt() async throws {
        let page = try await ScriptedPage(Self.box, scripts: "toolbar", "composer")
        let before = try await page.report(state) { $0 != nil }
        try await Task.sleep(for: .seconds(1))
        try await page.run(
            "document.styleSheets[0].insertRule('form { position: relative; top: 87px }')")
        let after = try await page.report(state) { $0?.frame != before?.frame }
        #expect(after?.frame.y == before.map { $0.frame.y + 87 })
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
