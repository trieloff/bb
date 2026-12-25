import Foundation
import Testing
import UIKit
import WebKit

@testable import BBVision

/// Runs menus.js in a real web view, on menus marked up as bb's are.
@MainActor
struct PageMenuTests {
    private final class Inbox: NSObject, WKScriptMessageHandler {
        var messages: [PageMenuMessage] = []
        func userContentController(
            _ controller: WKUserContentController, didReceive message: WKScriptMessage
        ) {
            (message.body as? String).flatMap(PageMenuMessage.init(json:)).map { messages.append($0) }
        }

        /// What the last one says.
        var menu: PageMenu? {
            messages.lazy.compactMap {
                switch $0 {
                case .open(_, _, let menu), .update(_, let menu): menu
                case .close, .logo: nil
                }
            }.last
        }
    }

    private struct TimedOut: Error {}

    private let inbox = Inbox()
    private let webView: WKWebView
    private let staged: Staged

    /// The page opens menus with `openMenu(items, trigger)` and records clicks.
    private static let page = """
        <button id="more" style="position:fixed;left:20px;top:30px;width:40px;height:50px"></button>
        <script>
          var clicks = [], outside = 0;
          function openMenu(html, trigger) {
            var wrapper = document.createElement("div");
            wrapper.setAttribute("data-radix-popper-content-wrapper", "");
            wrapper.innerHTML = '<div role="menu" data-state="open">' + html + "</div>";
            var menu = wrapper.firstChild;
            if (trigger) menu.setAttribute("aria-labelledby", trigger);
            menu.addEventListener("click", function (event) {
              var item = event.target.closest("[role^=menuitem]");
              clicks.push(item.id);
              if (item.dataset.opens) openMenu(item.dataset.opens, item.id);
              else if (!item.dataset.stays) closeMenus();
            });
            document.body.appendChild(wrapper);
          }
          // A popover with a list to search, which the page does by itself.
          function openPicker(names) {
            var wrapper = document.createElement("div");
            wrapper.setAttribute("data-radix-popper-content-wrapper", "");
            wrapper.innerHTML = '<div role="dialog" data-state="open" aria-label="Project">' +
              '<div cmdk-root=""><label cmdk-label="">Search projects</label>' +
              '<div cmdk-input-wrapper=""><input cmdk-input="" role="combobox" placeholder="Search projects"></div>' +
              '<div cmdk-list="" role="listbox"><div cmdk-group="">' +
              '<div cmdk-group-heading="" aria-hidden="true">Recent</div>' +
              '<div role="group"></div></div></div></div></div>';
            var input = wrapper.querySelector("input"), list = wrapper.querySelector("[role=group]");
            input.oninput = function () {
              list.innerHTML = names.filter((name) => name.includes(input.value)).map((name) =>
                '<div cmdk-item="" role="option" data-disabled="false" aria-disabled="false"' +
                (name === names[0] ? ' aria-current="true"' : "") + ">" + name + "</div>").join("") ||
                "<p>Nothing found</p>";
            };
            input.oninput();
            list.onclick = function (event) {
              clicks.push(event.target.textContent);
              wrapper.firstChild.dataset.state = "closed";
              setTimeout(closeMenus, 100);
            };
            document.body.appendChild(wrapper);
          }
          // bb's choice of a model, as it is when there's room for "More models" beside it.
          var picker = { provider: "Codex", model: "Sol", effort: "High", fast: false, level: null };
          function drawPicker() {
            var check = (on) => '<svg data-icon="Check" style="opacity:' + (on ? 1 : 0) + '"></svg>';
            var isDeep = picker.level === "reasoning", isWide = picker.level === "more";
            document.getElementById("picker").innerHTML =
              (isDeep ? '<div><div><button aria-label="Back to models"><svg data-icon="ChevronLeft" aria-hidden="true"></svg>Reasoning</button></div>' +
                '<div role="radiogroup" aria-label="Reasoning">' + ["Low", "High"].map((name) =>
                  '<button role="radio" aria-checked="' + (name === picker.effort) + '"><span>' + name +
                  '<span style="display:block">About ' + name + '</span></span></button>').join("") + "</div></div>"
                : '<div role="group" aria-label="Providers">' + ["Codex", "Pi"].map((name) =>
                  '<button title="' + name + '" aria-pressed="' + (name === picker.provider) + '">' +
                  '<span aria-hidden="true"><span data-provider-logo="data:image/svg+xml,' +
                  encodeURIComponent('<svg xmlns="http://www.w3.org/2000/svg" width="8" height="4"><rect width="8" height="4"/></svg>') +
                  '"></span></span></button>').join("") + "</div>") +
              '<div class="model-picker-body"' + (isDeep ? " hidden" : "") + "><div><div>Model</div>" +
              (picker.provider === "Pi" ? '<div>Could not load models for Pi. <a href="#">CLI not found</a></div>'
                : ["Sol", "Luna"].map((name) => '<button title="' + name + '" style="display:flex"' +
                  (name === "Luna" ? " disabled" : "") + "><span>" + name + '<span style="margin-left:6px">1M</span></span><span>' +
                  check(name === picker.model) + "</span></button>").join("") +
                  '<button aria-haspopup="menu" aria-expanded="' + isWide + '"><span>More models</span><svg data-icon="ChevronRight"></svg></button>') +
              '</div><div class="model-picker-settings"><div><button aria-label="Reasoning ' + picker.effort +
              '" style="display:flex">Reasoning<span>' + picker.effort + "</span></button></div>" +
              '<div><div title="Faster, for more"><span><svg data-icon="Zap"></svg><span>Fast mode</span></span>' +
              '<button role="switch" aria-checked="' + picker.fast + '" aria-label="Fast mode"></button></div></div>' +
              '<div><div>Speed</div><div role="radiogroup" aria-label="Speed"><button role="radio" aria-checked="true">Default</button>' +
              '<button role="radio" aria-checked="false">Slow</button></div></div>' +
              '<div><button><svg data-icon="MessageSquarePlus"></svg><span>Hand off</span></button></div></div></div>';
            var beside = document.getElementById("beside");
            if (isWide && !beside) {
              document.body.insertAdjacentHTML("beforeend", '<div id="beside" data-radix-popper-content-wrapper="">' +
                '<div role="dialog" data-state="open"><button title="Terra"><span>Terra</span><span>' + check(false) + "</span></button></div></div>");
              beside = document.getElementById("beside");
              beside.onclick = function () { Object.assign(picker, { model: "Terra", level: null }); drawPicker(); };
              beside.onkeydown = function (event) { if (event.key === "Escape") { picker.level = null; drawPicker(); } };
            } else if (!isWide && beside) beside.remove();
          }
          // Its contents arrive a moment after it opens.
          function openModels() {
            document.body.insertAdjacentHTML("beforeend", '<div data-radix-popper-content-wrapper="">' +
              '<div role="dialog" data-state="open" id="picker"><div role="status" aria-label="Loading model picker"></div></div></div>');
            document.getElementById("picker").onclick = function (event) {
              var button = event.target.closest("button"), words = button.textContent;
              if (button.matches("[role=switch]")) picker.fast = !picker.fast;
              else if (button.matches("[aria-label='Back to models']")) picker.level = null;
              else if (button.matches("[aria-haspopup]")) picker.level = "more";
              else if (button.matches("[aria-label^=Reasoning]")) picker.level = "reasoning";
              else if (button.matches("[aria-pressed]")) picker.provider = button.title;
              else if (picker.level === "reasoning") Object.assign(picker, { effort: words.split("About")[0], level: null });
              else clicks.push(words);
              drawPicker();
            };
            setTimeout(drawPicker, 200);
          }
          function closeMenus() {
            document.querySelectorAll("[data-radix-popper-content-wrapper]").forEach(function (w) {
              w.remove();
            });
          }
          // As bb's popovers do, a list only goes with the click, and a menu at once.
          document.addEventListener("pointerdown", function () {
            outside++;
            if (document.querySelector("[role=dialog] [cmdk-root]"))
              document.addEventListener("click", closeMenus, { once: true });
            else closeMenus();
          });
          // A sheet as bb draws one on a phone: kept once made, filled a moment
          // after it first opens, and closed by its backdrop.
          function openSheet(html) {
            var sheet = document.querySelector("[data-persistent-drawer-content]");
            if (!sheet) {
              document.body.insertAdjacentHTML("beforeend",
                '<div data-persistent-drawer-backdrop=""></div>' +
                '<div role="dialog" data-persistent-drawer-content="" data-state="open">' +
                '<div data-persistent-drawer-handle=""><div></div></div>' +
                '<h2 class="sr-only">Menu</h2><div data-responsive-drawer-placeholder=""></div></div>');
              sheet = document.body.lastElementChild;
              sheet.previousElementSibling.onclick = function () { sheet.dataset.state = "closed"; };
            }
            sheet.dataset.state = "open";
            setTimeout(function () {
              sheet.lastElementChild.innerHTML = html;
              sheet.lastElementChild.removeAttribute("data-responsive-drawer-placeholder");
            }, 40);
          }
        </script>
        """

    init() async throws {
        let source = try #require(Bundle.main.url(forResource: "menus", withExtension: "js"))
        let configuration = WKWebViewConfiguration()
        configuration.userContentController.add(inbox, name: WebShell.menuHandlerName)
        configuration.userContentController.addUserScript(
            WKUserScript(
                source: try String(contentsOf: source, encoding: .utf8) + "\ninstallMenus();",
                injectionTime: .atDocumentStart, forMainFrameOnly: true))
        webView = WKWebView(
            frame: CGRect(x: 0, y: 0, width: 800, height: 600), configuration: configuration)
        staged = try Staged(webView)
        webView.loadHTMLString(Self.page, baseURL: nil)
        try await wait { try await run("return typeof openMenu === 'function'") as? Bool == true }
    }

    private func wait(_ condition: () async throws -> Bool) async throws {
        for _ in 0..<150 {
            if try await condition() { return }
            try await Task.sleep(for: .milliseconds(20))
        }
        throw TimedOut()
    }

    @discardableResult
    private func run(_ script: String, _ arguments: [String: Any] = [:]) async throws -> Any? {
        try await webView.callAsyncJavaScript(
            script, arguments: arguments, in: nil, contentWorld: .page)
    }

    private func open(_ html: String, trigger: String? = nil) async throws -> (
        token: Int, anchor: CGRect, menu: PageMenu
    ) {
        inbox.messages = []
        try await run(
            "openMenu(html, trigger)", ["html": html, "trigger": trigger ?? NSNull()])
        try await wait { !inbox.messages.isEmpty }
        guard case .open(let token, let anchor, let menu) = inbox.messages[0] else {
            throw TimedOut()
        }
        return (token, anchor, menu)
    }

    private func hiddenMenus() async throws -> Int? {
        try await run("return document.querySelectorAll('[data-bb-vision-menu]').length") as? Int
    }

    @Test func readsAMenu() async throws {
        let (_, anchor, menu) = try await open(
            """
            <div>Thread</div>
            <div role="menuitem" id="copy"><svg data-icon="Copy" aria-hidden="true"></svg>Copy <b>link</b></div>
            <div role="separator"></div>
            <div role="group">
              <div role="menuitemcheckbox" aria-checked="true"><span style="display:block">Pinned</span><span style="display:block">On top</span></div>
              <div role="menuitem" data-disabled=""><span class="sr-only">Not now</span>Move<kbd>M</kbd></div>
            </div>
            <div role="separator"></div>
            <div role="menuitem" class="px-2 text-destructive">Delete</div>
            <div role="separator"></div>
            <div>Created today</div>
            """, trigger: "more")
        #expect(anchor == CGRect(x: 20, y: 30, width: 40, height: 50))
        #expect(menu.sections.map(\.title) == ["Thread", nil, nil, "Created today"])
        let items = menu.sections.flatMap(\.items)
        #expect(items.map(\.title) == ["Copy link", "Pinned", "Move", "Delete"])
        #expect(items.map(\.icon) == ["Copy", nil, nil, nil])
        #expect(items.map(\.subtitle) == [nil, "On top", nil, nil])
        #expect(items.map(\.checked) == [nil, true, nil, nil])
        #expect(items.map(\.disabled) == [false, false, true, false])
        #expect(items.map(\.destructive) == [false, false, false, true])
        #expect(try await hiddenMenus() == 1)
    }

    /// Hiding one of these would lose what the person needs from it.
    @Test(arguments: [
        #"<input placeholder="Search"><div role="menuitem">A</div>"#,
        #"<div role="menuitem">A <button>Remove</button></div>"#,
        "<div>Loading</div>",
    ])
    func leavesMenusItCannotShow(_ html: String) async throws {
        try await run("openMenu(html, null)", ["html": html])
        try await Task.sleep(for: .milliseconds(100))
        #expect(inbox.messages.isEmpty)
        #expect(try await hiddenMenus() == 0)
    }

    @Test func passesOnAChoice() async throws {
        let (token, _, menu) = try await open(
            #"<div role="menuitem" id="a">A</div><div role="menuitem" id="b">B</div>"#)
        try await run(
            "return await __bbVisionMenus.choose(token, id)",
            ["token": token, "id": menu.sections[0].items[1].id])
        #expect(try await run("return clicks.join()") as? String == "b")
        #expect(try await run("return outside") as? Int == 0)
    }

    @Test func hasTheAppListWhatNeedsMoreWords() async throws {
        let words = "No sandbox and no approvals: the agent can run anything on your machine."
        try await run("document.getElementById('more').setAttribute('aria-label', 'Permission mode')")
        let (token, _, menu) = try await open(
            #"<div role="menuitem" id="ask">Ask</div><div role="menuitem" id="full">Full<p>\#(words)</p></div>"#,
            trigger: "more")
        #expect(menu.isList && menu.search == nil)
        #expect(menu.title == "Permission mode")
        #expect(menu.sections[0].items.map(\.subtitle) == [nil, words])
        try await run(
            "return await __bbVisionMenus.choose(token, id)",
            ["token": token, "id": menu.sections[0].items[1].id])
        #expect(try await run("return clicks.join()") as? String == "full")
        #expect(inbox.messages.last == .close(token: token))
    }

    @Test func searchesThePagesList() async throws {
        try await run("openPicker(['shop', 'shipping', 'docs'])")
        try await wait { !inbox.messages.isEmpty }
        guard case .open(let token, _, let menu) = inbox.messages[0] else { throw TimedOut() }
        #expect(menu.isList)
        #expect(menu.title == "Project")
        #expect(menu.search == "Search projects")
        let recent = try #require(menu.sections.first { $0.title == "Recent" })
        #expect(recent.items.map(\.title) == ["shop", "shipping", "docs"])
        #expect(recent.items.map(\.checked) == [true, nil, nil])
        #expect(recent.items.map(\.disabled) == [false, false, false])

        func search(_ text: String) async throws -> PageMenu {
            inbox.messages = []
            try await run("__bbVisionMenus.search(token, text)", ["token": token, "text": text])
            try await wait { !inbox.messages.isEmpty }
            guard case .update(token, let menu) = inbox.messages[0] else { throw TimedOut() }
            return menu
        }
        #expect(try await search("zzz").sections.map(\.title).last == "Nothing found")
        let found = try await search("ship").sections.flatMap(\.items)
        #expect(found.map(\.title) == ["shipping"])
        try await run(
            "return await __bbVisionMenus.choose(token, id)", ["token": token, "id": found[0].id])
        #expect(try await run("return clicks.join()") as? String == "shipping")
        try await wait { inbox.messages.last == .close(token: token) }
        #expect(try await run("return outside") as? Int == 0)
    }

    @Test func leavesNothingOfThePagesBehindOnceAListIsLeft() async throws {
        try await run("openPicker(['shop', 'shipping', 'docs'])")
        try await wait { !inbox.messages.isEmpty }
        guard case .open(let token, _, _) = inbox.messages[0] else { throw TimedOut() }
        try await run("return await __bbVisionMenus.dismiss(token)", ["token": token])
        let lists = "return document.querySelectorAll('[role=dialog]').length"
        #expect(try await run(lists) as? Int == 0, "The page still shows its own")
    }

    @Test func hasTheAppListTheModels() async throws {
        try await run("openModels()")
        try await wait { try await hiddenMenus() == 1 }
        #expect(inbox.messages.isEmpty)
        try await wait { inbox.menu != nil }
        guard case .open(let token, _, let menu) = inbox.messages[0] else { throw TimedOut() }
        #expect(menu.title == "Model" && menu.isList && !menu.isFurther && menu.search == nil)
        #expect(menu.sections.map(\.style) == [.tabs, nil, .settings, .menu, .settings])
        let items = menu.sections.map(\.items)
        #expect(items[0].map(\.title) == ["Codex", "Pi"])
        #expect(items[0].map(\.checked) == [true, false])
        #expect(items[1].map(\.title) == ["Sol 1M", "Luna 1M", "More models"])
        #expect(items[1].map(\.checked) == [true, false, nil])
        #expect(items[1].map(\.disabled) == [false, true, false])
        #expect(items[1].map(\.submenu) == [false, false, true])
        #expect(items[2].map(\.title) == ["Reasoning", "Fast mode"])
        #expect(items[2].map(\.subtitle) == ["High", "Faster, for more"])
        #expect(items[2].map(\.isSwitch) == [false, true])
        #expect(menu.sections[3].title == "Speed")
        #expect(items[3].map(\.checked) == [true, false])
        #expect(items[4].map(\.title) == ["Hand off"])
        try await wait {
            inbox.messages.contains {
                if case .logo(let name, let data) = $0 {
                    name == items[0][0].logo && UIImage(data: data) != nil
                } else {
                    false
                }
            }
        }

        /// What it says once the person has chosen `title`.
        func choose(_ title: String) async throws -> PageMenu {
            let item = try #require(
                inbox.menu?.sections.flatMap(\.items).first { $0.title == title })
            inbox.messages = []
            try await run(
                "return await __bbVisionMenus.choose(token, id)", ["token": token, "id": item.id])
            try await wait { inbox.menu != nil }
            return try #require(inbox.menu)
        }
        func isOn(_ menu: PageMenu, _ title: String) -> Bool? {
            menu.sections.flatMap(\.items).first { $0.title == title }?.checked
        }

        let efforts = try await choose("Reasoning")
        #expect(efforts.isFurther && efforts.title == "Reasoning")
        #expect(efforts.sections.flatMap(\.items).map(\.title) == ["Low", "High"])
        #expect(efforts.sections.flatMap(\.items).map(\.subtitle) == ["About Low", "About High"])
        #expect(efforts.sections.flatMap(\.items).map(\.checked) == [false, true])
        #expect(try await choose("Low").sections[2].items[0].subtitle == "Low")
        #expect(isOn(try await choose("Fast mode"), "Fast mode") == true)

        let more = try await choose("More models")
        #expect(more.isFurther && more.title == "More models")
        #expect(more.sections.flatMap(\.items).map(\.title) == ["Terra"])
        #expect(try await hiddenMenus() == 2)
        inbox.messages = []
        try await run("__bbVisionMenus.back(token)", ["token": token])
        try await wait { inbox.menu?.isFurther == false }
        _ = try await choose("More models")
        #expect(isOn(try await choose("Terra"), "Sol 1M") == false)

        let failed = try await choose("Pi")
        #expect(failed.sections.contains { $0.title == "Could not load models for Pi. CLI not found" })
        #expect(failed.sections.flatMap(\.items).contains { $0.title == "CLI not found" })
        #expect(try await run("return outside") as? Int == 0)
        #expect(try await hiddenMenus() == 1)
    }

    @Test func slidesFromLessToMoreThinking() async throws {
        try await run(
            """
            document.body.insertAdjacentHTML("beforeend", `<div data-radix-popper-content-wrapper="">
              <div role="dialog" data-state="open"><div class="model-picker-body">
                <div><div>Model</div><button><span>Sol</span></button></div>
                <div class="model-picker-settings"><div>
                  <button aria-label="Reasoning Medium" style="display:flex">Reasoning<span>Medium</span></button>
                  <div><div><input type="range" min="0" max="2" step="1" value="1"
                    aria-label="Reasoning effort" aria-valuetext="Medium"></div>
                    <button title="Ultra" aria-pressed="false"><svg data-icon="Sparkles"></svg></button></div>
                </div></div></div></div></div>`);
            var slider = document.querySelector("input[type=range]");
            slider.addEventListener("input", () =>
              slider.setAttribute("aria-valuetext", ["Low", "Medium", "High"][slider.value]));
            """)
        try await wait { inbox.menu != nil }
        guard case .open(let token, _, let menu) = inbox.messages[0] else { throw TimedOut() }
        let section = try #require(menu.sections.first { $0.style == .slider })
        let slider = try #require(section.slider)
        #expect(section.title == "Reasoning effort" && section.items.map(\.title) == ["Ultra"])
        #expect(slider.value == 1 && slider.maximum == 2 && slider.text == "Medium")
        try await run(
            "__bbVisionMenus.slide(token, id, 2)", ["token": token, "id": slider.id])
        try await wait {
            inbox.menu?.sections.first { $0.style == .slider }?.slider?.text == "High"
        }
    }

    @Test func choosesWhatIsBesideAMenuInTheSamePlace() async throws {
        func menu(_ title: String, isList: Bool) throws -> PageMenu {
            let json = """
                {"title": "\(title)", "isList": \(isList), "isFurther": false, "sections": [{"items": [
                  {"id": "i", "title": "One", "disabled": false, "destructive": false,
                   "submenu": false, "isSwitch": false}]}]}
                """
            return try JSONDecoder().decode(PageMenu.self, from: Data(json.utf8))
        }
        let mode = try JSONDecoder().decode(
            PageComposer.Control.self,
            from: Data(
                """
                {"id": "c", "kind": "other", "title": "Permission mode", "label": "Edits",
                 "isOn": false, "isDisabled": false, "isMenu": true, "opensPanel": false}
                """.utf8))
        var calls: [String] = []
        var shown: PageChoices?
        let presenter = PageMenuPresenter(webView: webView) { function, _ in
            calls.append(function)
            return nil
        }
        presenter.onChoices = { shown = $0 }
        presenter.expect(
            from: .init(
                frame: .zero,
                companion: .init(
                    controls: { [mode] }, open: { calls.append("open \($0.id)") },
                    reopen: { calls.append("reopen") })))
        presenter.receive(.open(token: 1, anchor: .zero, menu: try menu("Model", isList: true)), scale: 1)
        let choices = try #require(shown)
        #expect(choices.title == "Model" && !choices.isFurther)

        choices.open(mode)
        try await wait { calls == ["dismiss", "open c"] }
        presenter.receive(.open(token: 2, anchor: .zero, menu: try menu("Mode", isList: false)), scale: 1)
        #expect(shown === choices && choices.isFurther && choices.title == "Permission mode")

        // What the page closes by itself leads back to where it began.
        choices.choose(choices.menu.sections[0].items[0])
        try await wait { calls.last == "reopen" }
        #expect(!choices.isFurther && choices.title == "Model")
        presenter.receive(.open(token: 3, anchor: .zero, menu: try menu("Model", isList: true)), scale: 1)
        presenter.receive(.close(token: 3), scale: 1)
        #expect(shown == nil)
    }

    @Test func opensASubmenuTheParentDoesNotContain() async throws {
        let (token, _, menu) = try await open(
            """
            <div role="menuitem" id="sort" aria-haspopup="menu"
              data-opens="<div role='menuitemradio' aria-checked='true' id='name' data-stays='1'>Name</div>">Sort by</div>
            """)
        #expect(menu.sections[0].items[0].submenu)
        let answer = try #require(
            try await run(
                "return await __bbVisionMenus.submenu(token, id)",
                ["token": token, "id": menu.sections[0].items[0].id]) as? [String: Any])
        let submenu = try JSONDecoder().decode(
            PageMenu.self, from: JSONSerialization.data(withJSONObject: answer))
        #expect(submenu.sections[0].items.map(\.title) == ["Name"])
        #expect(try await hiddenMenus() == 2)
        #expect(inbox.messages.count == 1)

        // The page keeps this menu open after a choice; the app's is gone.
        try await run(
            "return await __bbVisionMenus.choose(token, id)",
            ["token": token, "id": submenu.sections[0].items[0].id])
        #expect(try await run("return clicks.join()") as? String == "sort,name")
        #expect(
            try await run("return document.querySelectorAll('[role=menu]').length") as? Int == 0)
    }

    @Test func closesWithTheAppsMenuAndTheOtherWayRound() async throws {
        let first = try await open(#"<div role="menuitem">A</div>"#)
        try await run("return await __bbVisionMenus.dismiss(token)", ["token": first.token])
        #expect(
            try await run("return document.querySelectorAll('[role=menu]').length") as? Int == 0)

        let second = try await open(#"<div role="menuitem">A</div>"#)
        try await run("document.querySelector('[role=menu]').dataset.state = 'closed'")
        try await wait { inbox.messages.last == .close(token: second.token) }
    }

    @Test func givesUpAMenuThatChangesIntoSomethingElse() async throws {
        let (token, _, _) = try await open(#"<div role="menuitem">A</div>"#)
        try await run("document.querySelector('[role=menu]').innerHTML = '<input>'")
        try await wait { inbox.messages.last == .close(token: token) }
        #expect(try await hiddenMenus() == 0)
    }

    @Test func showsAPhonesSheetAsAMenu() async throws {
        let items = """
            <div>Thread</div><button type="button" role="menuitem">Copy link</button><hr>
            <button type="button" role="menuitem" disabled data-disabled="">Move</button>
            """
        try await run("openSheet(html)", ["html": items])
        #expect(try await hiddenMenus() == 2, "It shows before it has anything to show")
        try await wait { !inbox.messages.isEmpty }
        guard case .open(let token, _, let menu) = inbox.messages[0] else { throw TimedOut() }
        #expect(menu.sections.map(\.title) == ["Thread", nil])
        #expect(menu.sections.flatMap(\.items).map(\.disabled) == [false, true])

        try await run("return await __bbVisionMenus.dismiss(token)", ["token": token])
        let state = "return document.querySelector('[role=dialog]').dataset.state"
        #expect(try await run(state) as? String == "closed")

        inbox.messages = []
        try await run("openSheet(html)", ["html": items])
        try await wait { !inbox.messages.isEmpty }
    }

    @Test func leavesASheetThatIsMoreThanAMenu() async throws {
        try await run(
            "openSheet(html)",
            ["html": #"<input placeholder="Name"><button role="menuitem">A</button>"#])
        try await Task.sleep(for: .milliseconds(200))
        #expect(inbox.messages.isEmpty)
        #expect(try await hiddenMenus() == 0)
    }

    @Test func placesTheAnchorInAnEnlargedPage() {
        let bounds = CGRect(x: 0, y: 0, width: 1000, height: 800)
        #expect(
            PageMenuPresenter.frame(
                CGRect(x: 100, y: 40, width: 20, height: 20), scale: 1.25, within: bounds)
                == CGRect(x: 125, y: 50, width: 25, height: 25))
        #expect(
            PageMenuPresenter.frame(
                CGRect(x: 900, y: -20, width: 1, height: 1), scale: 1.25, within: bounds)
                == CGRect(x: 999, y: 0, width: 1, height: 1))
    }

    @Test func namesOnlySymbolsTheSystemHas() {
        for (icon, symbol) in PageMenuIcon.symbols {
            #expect(UIImage(systemName: symbol) != nil, "\(icon) → \(symbol)")
        }
    }
}
