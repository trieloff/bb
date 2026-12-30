import Foundation
import Testing

@testable import BBVision

struct SideTabTests {
    private func tab(_ json: String) throws -> SideTab {
        try #require(SideTab(try JSONDecoder().decode(JSONValue.self, from: Data(json.utf8))))
    }

    @Test func sendsBackWhatItDoesntKnow() throws {
        let json = #"{"id":"x:1:none","kind":"hologram","depth":3,"tilt":0.5,"parts":[true,null]}"#
        let tab = try tab(json)
        #expect(tab.content == .other("hologram") && tab.isListed && tab.title == "Hologram")
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        #expect(
            String(decoding: try encoder.encode(tab.json), as: UTF8.self)
                == #"{"depth":3,"id":"x:1:none","kind":"hologram","parts":[true,null],"tilt":0.5}"#)
    }

    @Test(arguments: [
        ("example.com/lamps?a=1", "https://example.com/lamps?a=1"),
        (" http://example.com ", "http://example.com"), ("localhost:3000", "http://localhost:3000"),
        ("192.168.0.7:80/a", "http://192.168.0.7:80/a"), ("lamps", nil), ("two lamps.com", nil),
        ("file:///etc/hosts", nil), ("javascript://a.b", nil), ("", nil),
    ])
    func readsAnAddress(text: String, address: String?) {
        #expect(SideTab.address(text)?.absoluteString == address)
    }

    @Test func saysNothingOfTheDesktopAPageIsOn() throws {
        let page = #""id":"browser:a:none","kind":"browser","title":"Lamps","url":"https://example.com/a""#
        #expect(try tab("{\(page)}").detail(among: []) == "example.com")
        #expect(try tab("{\(page),\"desktopTarget\":{\"hostId\":\"h\"}}").detail(among: []) == nil)
    }

    @Test func leavesTerminalsToRex() throws {
        let tab = try tab(#"{"id":"terminal:a:none","kind":"terminal","terminalId":"a"}"#)
        #expect(tab.content == .terminal && !tab.isListed)
    }

    @Test(arguments: [
        #"{"message":"The lamp is out."}"#,
        #"{"ok":false,"error":{"code":"handler_error","message":"The lamp is out."}}"#,
    ])
    func saysWhatWentWrong(answer: String) {
        let failure = ThreadBoard.RequestFailure(status: 500, answer: Data(answer.utf8))
        #expect(failure.localizedDescription == "The lamp is out.")
    }

    @Test func namesTabsAsTheWebAppDoes() throws {
        let file = SideFile(
            place: .workspace(environmentID: "env_a", projectID: nil, .current), path: "src/a b.ts",
            lines: 3...5)
        #expect(file.tab?.id == "workspace-file-preview:src%2Fa%20b.ts:env_a")
        let onMachine = SideFile(
            place: .machine(environmentID: "env_a", hostID: nil, threadID: "thr_b"), path: "/tmp/a.md")
        #expect(onMachine.tab?.id == "host-file-preview:%2Ftmp%2Fa.md:thread%3Athr_b%3Aenvironment%3Aenv_a")
    }

    @Test(arguments: [
        SideFile(
            place: .workspace(environmentID: "e", projectID: nil, .revision("4f2a")), path: "a.ts",
            lines: 1...2),
        SideFile(place: .machine(environmentID: nil, hostID: "h", threadID: nil), path: "/etc/hosts"),
        SideFile(place: .storage(environmentID: "e", threadID: "t"), path: "plan.md"),
        SideFile(place: .attachment(projectID: "p", name: "Plan.pdf"), path: "x/1"),
    ])
    func keepsAFileInATab(file: SideFile) throws {
        #expect(try #require(file.tab).content == .file(file))
        #expect(file.request != nil)
    }

    @Test func showsTheFileBehindAnEditor() throws {
        let tab = try tab(
            """
            {"id":"plugin-panel:x:none","kind":"plugin-panel","pluginId":"monaco","actionId":"file",
             "title":"a.ts","paramsJson":null,"fileOpenerOwner":{"kind":"workspace-file-preview",
             "environmentId":"e","projectId":null,"threadId":"t","tab":{"path":"src/a.ts",
             "lineRange":null,"source":{"kind":"working-tree"},"statusLabel":null}}}
            """)
        #expect(
            tab.content
                == .file(
                    .init(place: .workspace(environmentID: "e", projectID: nil, .current), path: "src/a.ts")))
    }

    @Test(arguments: [
        ("src/a.ts", "src/a.ts", nil), ("a.ts:12", "a.ts", 12...12), ("Makefile:3:9", "Makefile", 3...3),
        ("/tmp/a%20b.md#L4-L6", "/tmp/a b.md", 4...6), ("file:///tmp/a.md#L4", "/tmp/a.md", 4...4),
        ("vscode://file/tmp/a.ts:7", "/tmp/a.ts", 7...7), ("notes.md#top", "notes.md", nil),
    ] as [(String, String, ClosedRange<Int>?)])
    func readsLinksToFiles(address: String, path: String, lines: ClosedRange<Int>?) throws {
        let link = try #require(FileLink(address))
        #expect(link.path == path && link.lines == lines)
    }

    @Test(arguments: ["https://example.com/a.ts", "mailto:bee@example.com", "/", "docs/", "#top"])
    func leavesOtherLinksAlone(address: String) { #expect(FileLink(address) == nil) }

    @Test(arguments: [
        ("a.ts", SideFile.Kind.code), ("Makefile", .code), ("a.svg", .code), ("a.png", .picture),
        ("a.pdf", .document), ("a.mp4", .document), ("a.md", .markdown), ("a.html", .page),
        ("a.docx", .document), ("a.json", .code),
    ])
    func knowsWhatAFileIs(path: String, kind: SideFile.Kind) {
        #expect(SideFile(place: .storage(environmentID: nil, threadID: "t"), path: path).kind == kind)
    }

    @Test func findsAFilesNeighbours() {
        let file = SideFile(
            place: .workspace(environmentID: "e", projectID: nil, .current), path: "docs/a.md")
        #expect(file.neighbour("../src/b.ts") == "src/b.ts")
        #expect(file.neighbour("./c.md") == "docs/c.md")
        #expect(file.neighbour("../../d.md") == nil)
    }

    @Test(arguments: [
        ("b.png", "bb-api:environments/e/files/docs/b.png"),
        ("../b c.png?raw=true", "bb-api:environments/e/files/b c.png"),
        ("/b.png", "bb-api:environments/e/files/b.png"),
        ("https://example.com/b.png", "https://example.com/b.png"),
        ("../../b.png", "../../b.png"),
    ])
    func findsAFilesPictures(address: String, source: String) {
        let file = SideFile(
            place: .workspace(environmentID: "e", projectID: nil, .current), path: "docs/a.md")
        #expect(file.picture(address) == source)
    }

    @Test func findsPicturesBesideAFileOfTheMachine() {
        let file = SideFile(place: .machine(environmentID: "e", hostID: nil, threadID: "t"), path: "/tmp/a.md")
        #expect(file.picture("b.png") == "bb-api:threads/t/host-files/tmp/b.png")
        #expect(file.other("/tmp/b.md").path == "/tmp/b.md")
    }
}

struct CodeLineTests {
    @Test func numbersTheLinesOfAPatch() {
        let lines = CodeLine.lines(
            ofPatch: """
                diff --git a/a b/a
                --- a/a
                +++ b/a
                @@ -2,3 +2,3 @@ func a
                 one
                -two
                --- three
                +two!
                +three!
                @@ -9 +9 @@
                -nine
                \\ No newline at end of file
                +nine!

                """)
        #expect(lines.map(\.number) == [nil, 2, 3, 4, 3, 4, nil, 9, 9])
        #expect(
            lines.map(\.kind) == [
                .gap, .plain, .removed, .removed, .added, .added, .gap, .removed, .added,
            ])
        #expect(lines[3].text == "-- three")
        #expect(Set(lines.map(\.id)).count == lines.count)
    }

    @Test func leavesOutTheEndOfAText() {
        #expect(CodeLine.lines(of: "a\r\n\nb\n").map(\.text) == ["a", "", "b"])
    }

    @Test func callsAPatchAsThePluginDoes() {
        #expect(
            SideChanges.key("env_a", "origin/main", "src/a.ts", "1:2")
                == #"["env_a",{"type":"all","mergeBaseBranch":"origin/main"},false,"src/a.ts","1:2"]"#)
        #expect(
            SideChanges.key("e", nil, "a \"b\"", "1") == #"["e",{"type":"uncommitted"},false,"a \"b\"","1"]"#)
    }
}

/// The server's part, with another window at the same tabs.
@MainActor
private final class TabServer {
    struct Change: Decodable {
        let expectedRevision: Int
        let tabs: [JSONValue]
    }

    var revision = 1
    var tabs: [JSONValue]
    /// What happens elsewhere right before a change arrives.
    var meanwhile: (() -> Void)?
    var isBroken = false

    init(_ ids: [String]) { tabs = ids.map(Self.tab) }

    static func tab(_ id: String) -> JSONValue { ["id": .string(id), "kind": "browser", "url": ""] }
    var ids: [String?] { tabs.map { $0["id"]?.string } }

    func answer(_ request: ThreadBoard.Request) throws -> Data {
        if isBroken { throw ThreadBoard.RequestFailure(status: 500) }
        if request.method == "PUT" {
            meanwhile?()
            meanwhile = nil
            let change = try JSONDecoder().decode(Change.self, from: request.body ?? Data())
            guard change.expectedRevision == revision else {
                throw ThreadBoard.RequestFailure(status: 409)
            }
            tabs = change.tabs
            revision += 1
        }
        return try JSONEncoder().encode(
            JSONValue.object(["revision": .number(Double(revision)), "tabs": .array(tabs)]))
    }
}

@MainActor
struct SideTabsTests {
    private func tab(_ id: String) throws -> SideTab { try #require(SideTab(TabServer.tab(id))) }

    private func settled(_ isSo: () -> Bool) async -> Bool {
        for _ in 0..<2000 where !isSo() { try? await Task.sleep(for: .milliseconds(5)) }
        return isSo()
    }

    @Test func keepsWhatChangedElsewhere() async throws {
        let server = TabServer(["a", "b"])
        let tabs = SideTabs(threadID: "t") { try server.answer($0) }
        await tabs.load()
        server.meanwhile = {
            server.tabs = [TabServer.tab("b"), TabServer.tab("x")]
            server.revision += 1
        }
        tabs.open(try tab("c"))
        #expect(tabs.all.map(\.id) == ["a", "b", "c"], "It shows at once")
        #expect(await settled { server.ids == ["b", "x", "c"] })
        #expect(await settled { tabs.all.map(\.id) == ["b", "x", "c"] } && tabs.failure == nil)
    }

    @Test func asksAgainWhenThatFails() async throws {
        let server = TabServer(["a"])
        server.isBroken = true
        let tabs = SideTabs(threadID: "t", pauses: [.zero, .zero]) { request in
            defer { server.isBroken = false }
            return try server.answer(request)
        }
        await tabs.load()
        #expect(tabs.all.map(\.id) == ["a"])
    }

    @Test func putsThemInOrderAndCloses() async throws {
        let server = TabServer(["a", "b", "c", "d"])
        let tabs = SideTabs(threadID: "t") { try server.answer($0) }
        await tabs.load()
        tabs.arrange(["d", "a", "b"])
        tabs.close(["a"])
        #expect(tabs.all.map(\.id) == ["d", "c", "b"])
        #expect(await settled { server.ids == ["d", "c", "b"] })
    }

    @Test func takesBackWhatTheServerRefuses() async throws {
        let server = TabServer(["a"])
        let tabs = SideTabs(threadID: "t") { try server.answer($0) }
        await tabs.load()
        server.isBroken = true
        tabs.close(["a"])
        #expect(await settled { tabs.failure != nil })
        #expect(tabs.all.map(\.id) == ["a"])
    }
}

@MainActor
struct SideRoomTests {
    private func room() async -> SideRoom {
        let thread = ThreadReference(profileID: "p", threadID: "t", projectID: "j")
        let room = SideRoom(thread: thread) { request in
            switch request.path {
            case "threads/t": Data(#"{"environmentId":"e","projectId":"j"}"#.utf8)
            case "environments/e": Data(#"{"path":"/home/dev/app","hostId":"h"}"#.utf8)
            case "threads/t/tabs": Data(#"{"revision":1,"tabs":[]}"#.utf8)
            default: throw ThreadBoard.RequestFailure(status: 404)
            }
        }
        await room.load()
        return room
    }

    @Test func findsAFileWhereItLies() async throws {
        let room = await room()
        let inside = try #require(FileLink("/home/dev/app/src/a.ts:4"))
        #expect(
            room.file(.link(inside))
                == .init(
                    place: .workspace(environmentID: "e", projectID: nil, .current), path: "src/a.ts",
                    lines: 4...4))
        let beside = try #require(FileLink("/home/dev/apple/a.ts"))
        #expect(
            room.file(.link(beside))
                == .init(
                    place: .machine(environmentID: "e", hostID: nil, threadID: "t"),
                    path: "/home/dev/apple/a.ts"))
        #expect(room.file(.path("../secret")) == nil)
    }

    @Test func listsEachTabWhereItBelongs() async throws {
        let room = await room()
        room.open(.path("src/a.ts"))
        #expect(room.pane == .files && room.listed(in: .files).count == 1)
        room.open(.page(try #require(URL(string: "https://example.com"))))
        #expect(room.pane == .web && room.stops.count == 1)
        #expect(room.listed(in: .web).count == 1 && room.listed(in: .details).isEmpty)
        room.open(.changes)
        #expect(room.pane == .details && room.stops == [.changes])
        room.open(.files)
        #expect(room.pane == .files && room.stops.isEmpty)
    }

    @Test func goesBackOnceItsTabCloses() async throws {
        let room = await room()
        room.open(.path("src/a.ts"))
        let id = try #require(room.current?.id)
        #expect(room.stops == [.tab(id)] && room.tabs.listed.map(\.id) == [id])
        room.close([id])
        #expect(room.stops.isEmpty && room.tabs.listed.isEmpty && room.pane == .files)
    }
}

/// The page's part: a panel over everything, a button for it, and its tabs in the
/// page's storage.
@MainActor
struct SideScriptTests {
    private static let key = "bb.thread.fixedPanelTabsState-t-1"
    private static let page = """
        <button aria-label="Show right panel (⌘ J)"
          onclick="document.querySelector('[data-testid]').dataset.state = 'full'"></button>
        <div data-testid="secondary-panel-shelf" data-state="closed">
          <div data-testid="thread-secondary-panel-top-chrome">Tabs</div>
          <button data-panel-new-tab onclick="window.hasNew = true"></button>
        </div>
        """
    private static let seed = """
        side({ thread: "t", tab: "b", tabs: [{ id: "a" }, { id: "b" }] })
        """

    @Test func showsOneTabAndTellsOfOthers() async throws {
        let page = try await ScriptedPage(Self.page, scripts: Self.seed)
        let kept = try await page.run(
            """
            var kept = JSON.parse(localStorage.getItem("\(Self.key)")).secondary;
            window.result = [kept.activeTabId, kept.isOpen, kept.tabs.length].join();
            """)
        #expect(kept == "b,true,2")
        try await page.wait { page.sideMessages == [#"{"type":"ready"}"#] }
        let chrome = try await page.run(
            """
            window.result = getComputedStyle(document.querySelector("[data-testid*=chrome]")).display;
            """)
        #expect(chrome == "none")
        _ = try await page.run(
            """
            localStorage.setItem("\(Self.key)", JSON.stringify(
              { version: 1, secondary: { activeTabId: "c", isOpen: true, tabs: [{ id: "b" }, { id: "c" }] } }));
            localStorage.setItem("\(Self.key)", JSON.stringify(
              { version: 1, secondary: { activeTabId: "a", isOpen: true, tabs: [{ id: "a" }] } }));
            """)
        try await page.wait { page.sideMessages.count == 3 }
        #expect(page.sideMessages.dropFirst() == [#"{"type":"tab","id":"c"}"#, #"{"type":"gone"}"#])
    }

    /// WebKit has none by itself for what a script focused.
    @Test func asksForTheKeyboardAfterATap() async throws {
        let page = try await ScriptedPage(
            Self.page + "<textarea></textarea>", scripts: Self.seed)
        try await page.wait { page.sideMessages.count == 1 }
        let blurs = try await page.run(
            """
            var box = document.querySelector("textarea");
            var tap = () => box.dispatchEvent(new Event("touchend", { bubbles: true }));
            var blurs = 0;
            box.blur = () => { blurs++; HTMLElement.prototype.blur.call(box); };
            tap();
            box.focus();
            window.__bbVisionSide.refocus();
            tap();
            window.result = [blurs, document.activeElement === box].join();
            """)
        #expect(blurs == "1,true")
        try await page.wait { page.sideMessages.last == #"{"type":"keyboard"}"# }
    }

    @Test func opensThePageForANewTab() async throws {
        let page = try await ScriptedPage(
            Self.page, scripts: #"side({ thread: "t", tab: null, tabs: [] })"#)
        try await page.wait { page.sideMessages == [#"{"type":"ready"}"#] }
        #expect(try await page.run("window.result = String(window.hasNew)") == "true")
    }
}
