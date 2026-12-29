import SwiftUI
import Testing
import UIKit
import WebKit

@testable import BBVision

/// Pages an agent wrote, in the web view that keeps them apart.
@MainActor
struct AgentPageTests {
    @MainActor
    private final class Heard {
        var height: Double?
        var isTouched = false
    }

    private let heard = Heard()
    private let staged: StagedWindow
    private var window: UIWindow { staged.window }

    init() throws { staged = try StagedWindow(size: CGSize(width: 400, height: 600)) }

    private func show(_ page: String, size: DynamicTypeSize = .large) async throws -> WKWebView {
        let engine = try TimelineEngine()
        let look = PageLook.Look(isDark: true).json
        return try await show(
            engine.pageDocument(page, base: "http://bb.example.test/", look: look), engine.pageTheme(look), size: size)
    }

    private func show(
        _ document: String, _ theme: String, _ files: PageFiles? = nil, size: DynamicTypeSize = .large
    ) async throws -> WKWebView {
        let heard = heard
        window.rootViewController = UIHostingController(
            rootView: AgentPageFrame(
                document: document, theme: theme, files: files, onHeight: { heard.height = $0 },
                onTouch: { heard.isTouched = true }
            ).environment(\.dynamicTypeSize, size))
        window.isHidden = false
        for _ in 0..<1500 where heard.height == nil { try await Task.sleep(for: .milliseconds(20)) }
        var views: [UIView] = [window]
        while let view = views.popLast() {
            if let web = view as? WKWebView { return web }
            views += view.subviews
        }
        throw CancellationError()
    }

    @Test func tellsHowHighAPageIs() async throws {
        _ = try await show("<div style='height: 333px'>Tall</div>")
        let height = try #require(heard.height)
        #expect((333...420).contains(height))
    }

    /// It's laid out in the width that its size leaves, and says so by its height.
    @Test(arguments: [(DynamicTypeSize.large, 1.0), (.accessibility5, 1.5)])
    func growsWithTheText(size: DynamicTypeSize, scale: Double) async throws {
        #expect(PageStyle.scale(for: size) == scale)
        let width = """
            <body style="margin: 0"><div id="told"></div>
            <script>document.getElementById("told").style.height = 1000 + innerWidth + "px"</script></body>
            """
        _ = try await show(width, size: size)
        // It may tell its height once before it has its width.
        let expected = 1000 + 400 / scale
        for _ in 0..<1500 where abs((heard.height ?? 0) - expected) >= 3 {
            try await Task.sleep(for: .milliseconds(20))
        }
        let height = try #require(heard.height)
        #expect(abs(height - expected) < 3)
    }

    /// Long out of sight, it's only let go of if nobody put anything into it.
    @Test func tellsThatSomethingWasPutIn() async throws {
        let page = { (types: Bool) in
            """
            <p id="note" contenteditable>A</p>
            <script>setTimeout(() => {
              const note = document.getElementById("note");
              getSelection().selectAllChildren(note);
              note.dispatchEvent(new Event("input", { bubbles: true }));
              if (\(types)) document.execCommand("insertText", false, "Lamp");
              note.style.height = "700px";
            }, 200)</script>
            """
        }
        _ = try await show(page(false))
        for _ in 0..<1500 where (heard.height ?? 0) < 700 { try await Task.sleep(for: .milliseconds(20)) }
        #expect(!heard.isTouched)
        heard.height = nil
        _ = try await show(page(true))
        for _ in 0..<1500 where !heard.isTouched { try await Task.sleep(for: .milliseconds(20)) }
        #expect(heard.isTouched)
    }

    /// What it finds out it can only tell by its height, 40 points and more for
    /// each. A document without an address reads as having no cookies.
    @Test func keepsAPageFromCookiesAndTheApp() async throws {
        _ = try await show(
            """
            <div id="told">?</div>
            <script>
            var reached = 0;
            try { document.cookie = "a=b"; if (document.cookie) reached |= 1 } catch (e) {}
            try { localStorage.length; reached |= 2 } catch (e) {}
            try { parent.document.title; reached |= 4 } catch (e) {}
            if (window.webkit && webkit.messageHandlers && webkit.messageHandlers.bbAgentPage)
              reached |= 8;
            if (window.bb || window.__bbVisionAgentPage) reached |= 16;
            document.getElementById("told").style.height = 500 + 40 * reached + "px";
            </script>
            """)
        let height = try #require(heard.height)
        #expect((500..<540).contains(height))
    }

    @Test func showsTheFrameInTheMiddleOfNothing() async throws {
        let view = try await show("<p>Hello</p>")
        #expect(view.configuration.websiteDataStore.isPersistent == false)
        let sandbox = try await view.evaluateJavaScript(
            "document.querySelector('iframe').getAttribute('sandbox')") as? String
        #expect(sandbox == "allow-scripts allow-forms")
        #expect(try await view.evaluateJavaScript("typeof window.__bbVisionAgentPage") as? String == "undefined")
    }

    /// Its height tells again what it could do, once all of it is known.
    @Test func handsAPageItsFilesButDoesntLetItReadThem() async throws {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let picture = UIGraphicsImageRenderer(size: .init(width: 4, height: 4), format: format).pngData {
            UIColor.red.setFill()
            $0.fill(.init(x: 0, y: 0, width: 4, height: 4))
        }
        let there: [String: Data] = [
            "/docs/a b/look.css": Data("#told { width: 77px }".utf8),
            "/docs/a b/part.js": Data("export const part = 1".utf8),
            "/docs/toggle.png": picture, "/docs/a b/notes.txt": Data("Secret".utf8),
            "/other.js": Data("export const part = 1".utf8),
        ]
        var asked: [String] = []
        let files = PageFiles(folder: "docs/a b") { path in
            asked.append(path)
            guard let data = there[path] else { throw URLError(.fileDoesNotExist) }
            return data
        }
        let html = """
            <!doctype html><html><head><link rel="stylesheet" href="look.css"></head><body>
            <div id="told"></div><img src="../toggle.png">
            <script type="module">
            const load = (path) => import(new URL(path, document.baseURI));
            const can = async (what) => { try { return !!(await what()) } catch { return false } };
            await new Promise((done) => document.readyState === "complete" ? done() : addEventListener("load", done));
            const told = document.getElementById("told");
            const found = [
              told.offsetWidth === 77,
              document.querySelector("img").naturalWidth === 4,
              await can(() => load("part.js")),
              await can(async () => (await fetch("notes.txt")).ok),
              await can(async () => (await fetch("../toggle.png")).ok),
              await can(() => load("../../other.js")),
            ];
            const sum = found.reduce((sum, yes, index) => sum + (yes ? 2 ** index : 0), 0);
            document.body.style.margin = 0;
            document.body.replaceChildren(told);
            told.style.height = 1000 + 10 * sum + "px";
            </script></body></html>
            """
        let page = try #require(await CodeReader.shared.page(html, base: files.base, .init(isDark: true)))
        #expect(page.theme == "null" && files.base == "bb-file://here/docs/a%20b/")
        _ = try await show(page.document, page.theme, files)
        for _ in 0..<1500 where (heard.height ?? 0) < 1000 { try await Task.sleep(for: .milliseconds(20)) }
        #expect(heard.height == 1070, "\(asked)")
    }

    /// Only at an address of its own does a page find those beside it by `import()`.
    @Test func letsAPagesOwnScriptsImport() async throws {
        let files = PageFiles(folder: "docs", page: "lamps.html") { path in
            guard path == "/docs/part.js" else { throw URLError(.fileDoesNotExist) }
            return Data("export const height = 700".utf8)
        }
        let html = """
            <!doctype html><html><body style="margin: 0"><div id="told"></div>
            <script>import("./part.js").then((part) => {
              document.getElementById("told").style.height = part.height + "px";
            })</script></body></html>
            """
        let page = try #require(await CodeReader.shared.page(html, base: files.base, .init(isDark: true)))
        _ = try await show(page.document, page.theme, files)
        for _ in 0..<1500 where (heard.height ?? 0) < 700 { try await Task.sleep(for: .milliseconds(20)) }
        #expect(heard.height == 700)
    }

    @Test func handsOutAFilmInParts() async throws {
        var asked: [String] = []
        let files = PageFiles(folder: "docs") { _ in
            Data(repeating: 1, count: 100)
        } readPart: { path, range in
            asked.append("\(path) \(range)")
            return path.hasSuffix("whole.mp4") ? nil : .init(data: Data(repeating: 2, count: 10), place: "bytes 0-9/100")
        }
        func answer(_ name: String, _ range: String?) async throws -> (HTTPURLResponse, Data) {
            try #require(await files.answer(to: URL(string: "\(PageFiles.scheme)://here/docs/\(name)"), range: range))
        }
        let (part, data) = try await answer("lamp.mp4", "bytes=0-9")
        #expect(part.statusCode == 206 && data.count == 10)
        #expect(part.value(forHTTPHeaderField: "Content-Range") == "bytes 0-9/100")
        #expect(try await answer("whole.mp4", "bytes=0-9").0.statusCode == 200)
        #expect(try await answer("lamp.mp4", nil).1.count == 100)
        #expect(try await answer("lamp.png", "bytes=0-9").1.count == 100)
        #expect(asked == ["/docs/lamp.mp4 bytes=0-9", "/docs/whole.mp4 bytes=0-9"])
    }

    @Test func leavesRoomAsTheWebAppDoes() {
        let written = AgentPage.source("<p>Something else</p>")
        #expect(PageHeights.height(of: written, reported: nil) == 224)
        #expect(PageHeights.height(of: written, reported: 900) == 900)
        let capped = AgentPage.file("a.html", source: nil, height: 300)
        #expect(PageHeights.height(of: capped, reported: nil) == 300)
        #expect(PageHeights.height(of: capped, reported: 900) == 300)
        #expect(PageHeights.height(of: capped, reported: 120) == 120)
    }
}
