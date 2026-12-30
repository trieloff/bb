import Foundation
import Testing

@testable import BBVision

/// Runs places.js beside a sidebar marked up as bb's is.
@MainActor
struct PlacesScriptTests {
    private static let sidebar = """
        <div data-variant="sidebar" data-side="left" data-state="collapsed" data-collapsible="rail">
          <div data-sidebar="gap">gap</div>
          <div data-sidebar="panel">
            <nav data-testid="sidebar-navigation-rail">rail</nav>
            <div data-sidebar="collapsible-body">sections</div>
            <div id="gear"><button aria-label="Settings (⌘,)">gear</button></div>
          </div>
        </div>
        <button data-sidebar="trigger" onclick="toggle()"></button>
        <script>
          function toggle() {
            var sidebar = document.querySelector("[data-variant]");
            var isOpen = sidebar.dataset.state === "expanded";
            sidebar.dataset.state = isOpen ? "collapsed" : "expanded";
            sidebar.dataset.collapsible = isOpen ? "rail" : "";
          }
          localStorage.setItem("bb.plugin-nav-panels.2.all", JSON.stringify([
            { pluginId: "metrics", id: "home", path: "home", title: "Metrics", icon: "ChartColumn" },
            { pluginId: "automations", id: "automations", path: "automations", title: "Automations",
              icon: "TimeSchedule" },
            { pluginId: "quiet", id: "q", path: "q", title: "Quiet", icon: "", hideFromNavigation: true },
            { pluginId: "bb--skills", id: "skills", path: "library", title: "Skills", icon: "Zap" },
          ]));
          window.fetch = async () => ({ json: async () => ({ preferences: {
            "sidebar.pluginPanelOrder": { value: ["__bb__/skills", "metrics/home", "__bb__/extensions"] },
            "sidebar.visiblePluginPanels": { value: ["metrics/home", "__bb__/extensions"] },
          } }) });
        </script>
        """

    private func places(_ message: PageMessage) -> [PagePlaces.Place]? {
        if case .places(let places) = message { places } else { nil }
    }

    @Test func listsThePagesInThePersonsOrder() async throws {
        let page = try await ScriptedPage(Self.sidebar, scripts: "places")
        let listed = try await page.report(places) { $0.first?.title == "Skills" }
        #expect(listed.map(\.title) == ["Skills", "Metrics", "Plugins", "Automations"])
        #expect(
            listed.map(\.path)
                == ["/skills", "/plugins/metrics/home", "/plugins", "/plugins/automations/automations"])
        // One the person hasn't sorted yet is in view, as in the page.
        #expect(listed.map(\.isShown) == [false, true, true, true])
        #expect(listed.map(\.image).allSatisfy { $0 != "puzzlepiece.extension" })
    }

    @Test func keepsOnlyTheSectionsOfSettings() async throws {
        let page = try await ScriptedPage(Self.sidebar, scripts: "places")
        try await page.wait { page.messages.contains(.sections(false)) }
        let seen = """
            result = ["[data-sidebar=gap]", "nav", "[data-sidebar=collapsible-body]", "#gear"]
              .map((name) => document.querySelector(name).getClientRects().length > 0).join();
            """
        #expect(try await page.run(seen) == "false,false,false,false")

        func go(to path: String) async throws {
            try await page.run(
                """
                history.pushState(null, "", "\(path)");
                document.body.append(document.createElement("i"));
                """)
        }
        /// Whether the app was last told that there are sections.
        func hasSections() -> Bool? {
            page.messages.lazy.compactMap { if case .sections(let isOffered) = $0 { isOffered } else { nil } }.last
        }
        try await go(to: "/settings/appearance")
        try await page.wait { hasSections() == true }
        #expect(try await page.run(seen) == "true,false,true,false")

        // The person may put them away, and gets them back.
        try await page.run("__bbVisionPlaces.toggleSections();")
        try await go(to: "/settings/keyboard")
        #expect(try await soon { try await page.run(seen) == "false,false,false,false" })
        try await page.run("__bbVisionPlaces.toggleSections();")

        try await go(to: "/")
        try await page.wait { hasSections() == false }
        #expect(try await page.run(seen) == "false,false,false,false")
    }
}
