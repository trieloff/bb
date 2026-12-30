import Foundation
import Testing

@testable import BBVision

/// Runs notices.js over what bb puts above its message box, and its short
/// notices.
@MainActor
struct NoticesScriptTests {
    /// A page without a message box, as for an archived thread.
    private static func page(_ cards: String) -> String {
        """
        <div data-thread-window><div data-scroll-footer><div data-promptbox-shell>
          <div id="stack">\(cards)</div>
        </div></div></div>
        <section><ol data-sonner-toaster></ol></section>
        <script>
        var log = [];
        document.addEventListener("click", (event) => {
          const control = event.target.closest("button, a");
          if (!control) return;
          event.preventDefault();
          log.push(control.getAttribute("aria-label") || control.innerText);
          const region = document.getElementById(control.getAttribute("aria-controls"));
          if (!region) return;
          const isOpen = control.getAttribute("aria-expanded") === "true";
          control.setAttribute("aria-expanded", String(!isOpen));
          region.setAttribute("aria-hidden", String(isOpen));
          region.inert = isOpen;
        });
        function toast(contents) {
          document.querySelector("ol").insertAdjacentHTML("afterbegin",
            `<li data-sonner-toast data-visible="true" data-removed="false">${contents}</li>`);
        }
        </script>
        """
    }

    private func state(_ message: PageMessage) -> PageNotices.State? {
        if case .notices(let state) = message { state } else { nil }
    }

    private func open(_ cards: String) async throws -> ScriptedPage {
        try await ScriptedPage(
            Self.page(cards), scripts: "toolbar", "box", "dialogs", "notices")
    }

    private static let log = "result = log.join('|')"

    private static let archived = """
        <section aria-label="Thread history"><div style="display: flex">
          <div style="display: contents"><button aria-expanded="false" aria-controls="more"
            aria-label="Parent Plan the release"><svg data-icon="UserRound"></svg></button></div>
          <div role="status" aria-label="Thread is archived"><svg data-icon="Archive"></svg>
            <span aria-hidden="true">Thread is archived</span></div>
          <div><button>Unarchive</button></div>
        </div>
        <section role="region" id="more" aria-hidden="true" inert>
          <div>This thread is a child of <a href="#">Plan the release</a>.</div>
          <button aria-expanded="true" aria-controls="more" aria-label="Collapse parent thread"></button>
        </section></section>
        """

    @Test func readsAndPressesACard() async throws {
        let page = try await open(Self.archived)
        var shown = try await page.report(state) { $0.hasCards }
        let card = try #require(shown.cards.first)
        #expect(card.title == "Thread is archived" && card.icon == "Archive")
        #expect(card.actions.map(\.title) == ["Unarchive"])
        #expect(card.told(.archived) == card)
        let settled = card.told(.settled)
        #expect(settled.title == "Thread is settled" && settled.icon == "Check")
        #expect(settled.actions.map(\.title) == ["Un-settle"])
        #expect(shown.frame != nil)
        let chip = try #require(shown.chips.first)
        #expect(chip.label == "Parent Plan the release" && chip.icon == "UserRound")
        #expect(chip.brief == "Plan the release")
        #expect(chip.isOpen == false && chip.items.isEmpty)
        let look = "getComputedStyle(document.querySelector('#stack > section'))"
        #expect(try await page.run("result = \(look).opacity + \(look).position") == "0absolute")

        try await page.run("__bbVisionNotices.press('\(card.actions[0].id)')")
        try await page.run("__bbVisionNotices.press('\(chip.id)')")
        #expect(try await page.run(Self.log) == "Unarchive|Parent Plan the release")
        shown = try await page.report(state) { $0.chips.first?.isOpen == true }
        #expect(shown.chips.first?.items.map(\.kind) == [.words, .button])
        #expect(shown.chips.first?.items.first?.title == "This thread is a child of Plan the release.")
        #expect(shown.cards.first?.title == "Thread is archived")

        try await page.run("__bbVisionNotices.setHeight(90)")
        #expect(
            try await page.run("result = document.getElementById('stack').offsetHeight") == "90")
    }

    /// It leaves its buttons out where its own box is narrow, such as on a
    /// closed iPhone Duo.
    @Test func hasTheButtonsThePageHasNoRoomFor() async throws {
        let page = try await open(
            """
            <style>[data-promptbox-hide-tiny] { display: none !important; }</style>
            <section aria-label="Thread history"><div style="display: flex">
              <div role="status" aria-label="Thread is archived"><svg data-icon="Archive"></svg>
                <span aria-hidden="true">Thread is archived</span></div>
              <div data-promptbox-hide-tiny><button>Unarchive</button>
                <button style="display: none">Hidden anyway</button></div>
            </div></section>
            """)
        let card = try #require(try await page.report(state) { $0.hasCards }.cards.first)
        #expect(card.title == "Thread is archived" && card.message == nil)
        #expect(card.actions.map(\.title) == ["Unarchive"])
        try await page.run("__bbVisionNotices.press('\(card.actions[0].id)')")
        #expect(try await page.run(Self.log) == "Unarchive")
    }

    @Test func makesALineOfWhatThePageKnowsOfTheThread() async throws {
        let page = try await open(
            """
            <section aria-label="Thread context before sending"><div style="display: flex">
              <button aria-expanded="true" aria-controls="files"
                aria-label="Changed files: Uncommitted, 2 files"><svg data-icon="FileDiff"></svg>
                <span>Uncommitted · +12 −3</span></button>
              <div style="display: contents"><a href="#" aria-label="Pull request 12: Ready">
                <img alt=""><span>PR #12</span></a></div>
              <div><button>Merge</button><button aria-haspopup="menu" aria-label="Choose how">
                <svg data-icon="ChevronDown"></svg></button></div>
            </div>
            <section role="region" id="files"><ul>
              <li><button aria-label="Open a.txt"><span>a.txt</span></button></li>
            </ul></section></section>
            """)
        let shown = try await page.report(state) { $0.hasCards }
        #expect(shown.cards.isEmpty)
        #expect(
            shown.chips.map(\.label) == ["Uncommitted · +12 −3", "PR #12", "Merge", nil])
        #expect(shown.chips.allSatisfy { $0.brief == nil })
        #expect(shown.chips.map(\.isOpen) == [true, nil, nil, nil])
        #expect(shown.chips.map(\.opensMenu) == [false, false, false, true])
        #expect(shown.chips[0].items.map(\.kind) == [.row])
        #expect(shown.chips[0].items.first?.value == "a.txt")
    }

    @Test func leavesToThePageWhatItCantRead() async throws {
        let page = try await open(
            """
            <section aria-label="Goal"><p>Ship it</p><input value="50"></section>
            <section aria-label="Queued messages"><p>One more thing</p></section>
            <section aria-label="Model fallback"><div role="status" style="display: flex">
              <svg data-icon="AlertTriangle"></svg><span>Model fallback</span>
              <span>Switched from A to B</span>
              <button aria-label="Dismiss model fallback"><svg data-icon="X"></svg></button>
            </div></section>
            """)
        let shown = try await page.report(state) { $0.hasCards }
        #expect(shown.cards.map(\.title) == ["Model fallback"])
        #expect(shown.cards.first?.message == "Switched from A to B")
        #expect(shown.cards.first?.dismiss != nil && shown.cards.first?.actions.isEmpty == true)
        let seen = try await page.run(
            """
            result = [...document.querySelectorAll("#stack > section")]
              .map((card) => getComputedStyle(card).opacity).join();
            """)
        #expect(seen == "1,1,0")
    }

    @Test func readsShortNotices() async throws {
        let page = try await open("")
        try await page.run(
            """
            toast(`<svg data-icon="AlertCircle"></svg><div data-testid="app-toast-title">Didn't save</div>
              <div data-testid="app-toast-description">The disk is full.</div>
              <button>Show more</button><button>Try again</button>
              <button aria-label="Dismiss notification"><svg data-icon="X"></svg></button>`);
            """)
        var shown = try await page.report(state) { !$0.toasts.isEmpty }
        let toast = try #require(shown.toasts.first)
        #expect(toast.title == "Didn't save" && toast.message == "The disk is full.")
        #expect(toast.icon == "AlertCircle")
        #expect(toast.actions.map(\.title) == ["Try again"])
        #expect(try await page.run("result = getComputedStyle(document.querySelector('li')).opacity") == "0")
        try await page.run("__bbVisionNotices.press('\(try #require(toast.dismiss))')")
        #expect(try await page.run(Self.log) == "Dismiss notification")
        try await page.run("document.querySelector('li').setAttribute('data-removed', 'true')")
        shown = try await page.report(state) { $0.toasts.isEmpty }

        // A plugin's own can have anything in it.
        try await page.run("toast('<canvas></canvas><b data-title>Playing</b>')")
        try await Task.sleep(for: .milliseconds(300))
        #expect(try await page.run("result = getComputedStyle(document.querySelector('li')).opacity") == "1")
    }
}
