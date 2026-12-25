import Testing

@testable import BBVision

@MainActor
struct PanelScriptTests {
    /// The right panel as bb builds it, as far as the script looks at it.
    private static let page = """
        <button id="toggle" aria-label="Show right panel" onclick="open_()">Panel</button>
        <div id="panel" hidden>
          <div role="toolbar" aria-label="Right panel views">
            <button onclick="window.opened = 'info'">Info</button>
            <button onclick="window.opened = 'diff'">Diff</button>
            <button data-panel-new-tab aria-label="Open new tab (⌘T)" onclick="
              document.getElementById('new').hidden = false">+</button>
          </div>
          <div id="new" hidden>
            <button id="file-search-result-start-terminal" data-panel-new-tab-item
              onclick="window.opened = 'terminal'">Start terminal</button>
          </div>
        </div>
        <script>
        function open_() {
          document.getElementById("toggle").setAttribute("aria-label", "Hide right panel")
          document.getElementById("panel").hidden = false
        }
        </script>
        """

    private func open(_ name: String) async throws -> (Bool?, String?) {
        let page = try await ScriptedPage(Self.page, scripts: "toolbar", "panel")
        let isThere = try await page.webView.callAsyncJavaScript(
            "return await __bbVisionPanel.open(name)", arguments: ["name": name], in: nil,
            contentWorld: .page) as? Bool
        return (isThere, try await page.run("window.result = window.opened"))
    }

    @Test(arguments: [("terminal", "terminal"), ("changes", "diff"), ("info", "info")])
    func opensWhatOnlyThePanelHas(_ name: String, _ opened: String) async throws {
        #expect(try await open(name) == (true, opened))
    }

    @Test func saysWhenThereIsNoSuchThing() async throws {
        let (isThere, opened) = try await open("side-chat")
        #expect(isThere == false && opened == "undefined")
    }
}
