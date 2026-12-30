import A2UICore
import Foundation
import SwiftUI
import Testing
import UIKit

@testable import BBVision

/// The samples of bb's plugin a2ui, which its own tests read as well: both apps take the
/// same surfaces and refuse the same ones.
struct SurfaceTests {
    struct Samples: Decodable {
        struct Surface: Decodable, CustomTestStringConvertible {
            let file: String
            let ok: Bool
            let reason: String?
            let kinds, ids: [String]?
            let hasMissing, hasActions: Bool?
            let messages: Int?
            /// What its calls give, by component and property.
            let results: [String: JSONValue]?
            var testDescription: String { file }
        }
        struct Call: Decodable, CustomTestStringConvertible {
            let why: String
            let args: [String: JSONValue]
            let value: JSONValue?
            let fails: Bool?
            var testDescription: String { why }
        }
        struct Component: Decodable {
            let valid: Bool
            let why: String?
            let component: JSONValue
        }
        struct Chart: Decodable, CustomTestStringConvertible {
            let name: String
            let data: JSONValue
            let x, y: String
            let series: String?
            let xs, names: [String]
            let values: [[Double?]]
            let low, high: Double
            var testDescription: String { name }
        }
        struct Address: Decodable {
            let text: String
            let source, path: String?
            let refused: Bool?
        }
        struct Place: Decodable { let path, text, place: String }

        let limits: [String: Int]
        let surfaces: [Surface]
        let components: [Component]
        let charts: [Chart]
        let numbers: [JSONValue]
        let addresses: [Address]
        let places: [Place]
        let calls: [Call]
    }

    private final class Here {}

    static func text(of file: String) throws -> String {
        let folder = try #require(Bundle(for: Here.self).url(forResource: "Surfaces", withExtension: nil))
        return try String(contentsOf: folder.appending(path: file), encoding: .utf8)
    }

    static let samples = Result {
        try JSONDecoder().decode(Samples.self, from: Data(text(of: "index.json").utf8))
    }

    private static var surfaces: [Samples.Surface] { (try? samples.get().surfaces) ?? [] }
    private static var charts: [Samples.Chart] { (try? samples.get().charts) ?? [] }

    @Test func hasTheSamples() throws {
        let samples = try Self.samples.get()
        #expect(samples.surfaces.count > 10 && samples.charts.count > 2)
        #expect(samples.limits["fenceBytes"] == SurfaceText.Limit.message)
        #expect(samples.limits["fileBytes"] == SurfaceText.Limit.file)
        #expect(samples.limits["messages"] == SurfaceText.Limit.messages)
        #expect(samples.limits["components"] == SurfaceText.Limit.components)
        #expect(samples.limits["depth"] == SurfaceText.Limit.depth)
        #expect(samples.limits["codeBytes"] == SurfaceText.Limit.code)
        #expect(samples.limits["resultBytes"] == SurfaceText.Limit.result)
        #expect(samples.limits["callMemoryBytes"] == SurfaceText.Limit.callMemory)
        #expect(samples.limits["callMilliseconds"] == Int(SurfaceText.Limit.callSeconds * 1000))
    }

    @Test(arguments: surfaces) func readsASurface(sample: Samples.Surface) throws {
        do {
            let text = try SurfaceText(Self.text(of: sample.file), check: SurfaceCatalog.check)
            #expect(sample.ok)
            #expect(text.kinds == Set(sample.kinds ?? []))
            #expect(text.hasMissing == sample.hasMissing)
            #expect(text.hasActions == sample.hasActions)
            if let count = sample.messages { #expect(text.messages.count == count) }
            if let ids = sample.ids {
                let parts = text.messages.flatMap { message in
                    ["createSurface", "updateComponents"].flatMap { message[$0]?["components"]?.array ?? [] }
                }
                #expect(parts.compactMap { $0["id"]?.string } == ids)
            }
        } catch let refusal as SurfaceText.Refusal {
            #expect(!sample.ok && refusal.rawValue == sample.reason)
        }
    }

    @Test(arguments: surfaces.filter(\.ok)) @MainActor func makesASurface(sample: Samples.Surface) throws {
        let text = try SurfaceText(Self.text(of: sample.file), check: SurfaceCatalog.check)
        let model = try SurfaceModel(text, place: nil, environmentID: nil) { _ in Data() }
        #expect(model.root?.id == "root" && model.root?.state == .resolved)
    }

    @Test func checksParts() throws {
        for sample in try Self.samples.get().components {
            guard case .object(let component) = sample.component else { continue }
            let isSound = SurfaceCatalog.check(component) != nil
            #expect(isSound == sample.valid, "\(sample.why ?? "") \(component)")
        }
    }

    @Test(arguments: charts) func arrangesAChart(sample: Samples.Chart) {
        let data = SurfaceChartData(sample.data, x: sample.x, y: sample.y, series: sample.series)
        #expect(data.xs == sample.xs && data.series == sample.names)
        #expect(sample.names.map { name in sample.xs.map { data.value($0, name) } } == sample.values)
        #expect(data.low == sample.low && data.high == sample.high)
    }

    @Test func writesNumbers() throws {
        for case .array(let sample) in try Self.samples.get().numbers {
            guard sample.count == 3, case .number(let number) = sample[0], let unit = sample[1].string else {
                Issue.record("\(sample)")
                continue
            }
            #expect(SurfaceNumber.text(number, unit: unit) == sample[2].string)
        }
    }

    @Test func staysInItsFolders() throws {
        for sample in try Self.samples.get().addresses {
            let address = SurfaceAddress(sample.text)
            switch sample.source {
            case "workspace": #expect(address == .workspace(sample.path ?? ""))
            case "thread-storage": #expect(address == .storage(sample.path ?? ""))
            default: if sample.refused == true { #expect(address == nil) }
            }
        }
        #expect(SurfaceAddress("file:///etc/hosts") == nil && SurfaceAddress("javascript:alert(1)") == nil)
        #expect(SurfaceAddress("workspace: two words") == nil && SurfaceAddress("") == nil)
    }

    @Test func namesAPlaceAsTheWebAppDoes() throws {
        for sample in try Self.samples.get().places {
            let place = SurfacePlace(threadID: "thr_a", file: sample.path, text: sample.text)
            #expect(place.messageId == sample.place)
        }
    }

    // MARK: - In a message

    @Test func findsSurfacesInAMessage() {
        let text = MessageText(
            """
            Before
            ```a2ui
            {"a":1}
            ```
            ::a2ui{file="reports/day-one.a2ui.json" source=workspace}
            ~~~A2UI
            {"b":2}
            ~~~
            ````md
            ```a2ui
            ````
            ::a2ui{file=b.a2ui.jsonl title="All of it"}
            """)
        #expect(text.blocks.count == 6)
        #expect(text.blocks[1] == .surface(.written(#"{"a":1}"#, index: 0)))
        #expect(
            text.blocks[2]
                == .surface(.file("reports/day-one.a2ui.json", title: "day one", isInWorkspace: true)))
        #expect(text.blocks[3] == .surface(.written(#"{"b":2}"#, index: 1)))
        #expect(text.blocks[4] == .code(language: "md", "```a2ui"))
        #expect(text.blocks[5] == .surface(.file("b.a2ui.jsonl", title: "All of it", isInWorkspace: false)))
    }

    @Test func waitsForTheEndOfASurface() {
        #expect(MessageText("Look:\n```a2ui\n{\"a\"").blocks.last == .unfinishedSurface)
        #expect(MessageText("```a2ui-0\n{}\n```").blocks.count == 1)
    }

    /// What a surface says has no pages, pictures or surfaces of its own.
    @Test func keepsWordsToWords() {
        let text = MessageText(surface: "**Two** ![x](https://example.com/a.png)\n\n```inline-vis\n<p>\n```")
        #expect(text.blocks.contains(.code(language: "inline-vis", "<p>")))
        #expect(!text.blocks.contains { if case .pictures = $0 { true } else { false } })
        #expect(MessageText(surface: "## A\n- **b** `c`").plain == "A b c")
    }

    @Test func leadsToAFile() throws {
        let link = try #require(SurfaceLink(path: "a b/ü.a2ui.json", isInWorkspace: false))
        #expect(link.url.flatMap(SurfaceLink.init) == link)
        #expect(SurfaceLink(path: "../a.a2ui.json", isInWorkspace: true) == nil)
        let odd = try #require(SurfaceLink(path: "100%25%20done.a2ui.json", isInWorkspace: true))
        #expect(odd.path == "100% done.a2ui.json" && odd.url.flatMap(SurfaceLink.init) == odd)
        for sample in try Self.samples.get().addresses where sample.refused == true {
            let path = try #require(sample.text.split(separator: ":", maxSplits: 1).last.map(String.init))
            #expect(SurfaceLink(path: path, isInWorkspace: true) == nil, "\(path)")
        }
        #expect(URL(string: "bb-surface://storage?path=%252e%252e/a.a2ui.json").flatMap(SurfaceLink.init) == nil)
        #expect(SideFile(place: .storage(environmentID: nil, threadID: "t"), path: "a.A2UI.json").kind == .surface)
        #expect(SideFile(place: .storage(environmentID: nil, threadID: "t"), path: "a.json").kind == .code)
    }

    // MARK: - Layout and dates

    @Test func sharesARow() {
        #expect(SurfaceRow.widths([50, 60], [0, 0], in: 200, least: 140) == [50, 60])
        #expect(SurfaceRow.widths([400, 60], [0, 0], in: 300, least: 140) == [240, 60])
        #expect(SurfaceRow.widths([400, 400], [0, 0], in: 250, least: 140) == nil)
        #expect(SurfaceRow.widths([400, 400], [1, 2], in: 600, least: 140) == [200, 400])
        #expect(SurfaceRow.widths([400, 400], [1, 2], in: 300, least: 140) == nil)
        #expect(SurfaceRow.widths([400, 20], [1, 0], in: 200, least: 140) == [180, 20])
    }

    @Test func readsAndWritesDates() throws {
        for (text, kind) in [
            ("2026-03-04", SurfaceDate.Kind.date), ("09:30", .time), ("2026-03-04T09:30", .both),
        ] {
            #expect(SurfaceDate.write(try #require(SurfaceDate.read(text)), kind) == text)
        }
        #expect(SurfaceDate.read("2026-02-30") == nil && SurfaceDate.read("soon") == nil)
        #expect(SurfaceDate.read("2026-03-04T09:30:00Z") == Date(timeIntervalSince1970: 1_772_616_600))
    }
}

/// What the person does with one.
@MainActor
struct SurfaceTapTests {
    private final class Server {
        var asked: [(path: String, body: JSONValue)] = []
        var answers: [String: String] = [:]

        func send(_ request: ThreadBoard.Request) throws -> Data {
            asked.append((request.path, try JSONDecoder().decode(JSONValue.self, from: request.body ?? Data())))
            guard let answer = answers[request.path] else { throw URLError(.cannotConnectToHost) }
            return Data(#"{"ok":true,"result":\#(answer)}"#.utf8)
        }
    }

    private static let sendPath = "plugins/a2ui/rpc/send"
    private static let place = SurfacePlace(threadID: "thr_abcd", messageID: "m", index: 0)

    private func surface(_ server: Server, _ source: String = form) throws -> SurfaceModel {
        try SurfaceModel(
            SurfaceText(source, check: SurfaceCatalog.check), place: Self.place, environmentID: nil,
            send: server.send)
    }

    private static let form = """
        {"createSurface":{"surfaceId":"s","dataModel":{"note":"Hi","who":["a"]},"components":[
        {"id":"root","component":"Column","children":["note","go","away"]},
        {"id":"note","component":"TextField","label":"Note","value":{"@path":"/note"}},
        {"id":"go","component":"Button","child":"words","action":{"event":{"name":"go","context":{"note":{"@path":"/note"}}}}},
        {"id":"words","component":"Text","text":"**Send** it"},
        {"id":"away","component":"Text","text":"There"}]}}
        """

    private func part(_ id: String, of surface: SurfaceModel) throws -> Node {
        try #require(surface.root?.children(for: "children").first { $0.id == id })
    }

    private func settle(_ surface: SurfaceModel) async throws {
        for _ in 0..<100 where surface.deliveries.values.contains(.sending) {
            try await Task.sleep(for: .milliseconds(10))
        }
    }

    @Test func sendsOnlyWithATap() async throws {
        let server = Server()
        server.answers[Self.sendPath] = #"{"delivery":"sent","sent":null}"#
        let surface = try surface(server)
        let button = try part("go", of: surface)
        button.action(for: "action", userActivation: true)?()
        #expect(server.asked.isEmpty && surface.deliveries.isEmpty)

        surface.tap(button)
        #expect(surface.deliveries["go"] == .sending && !surface.canTap(button))
        try await settle(surface)
        #expect(surface.deliveries["go"] == .sent && server.asked.count == 1)
        let body = try #require(server.asked.first?.body)
        #expect(body["label"]?.string == "Send it")
        #expect(body["action"]?["context"]?["note"]?.string == "Hi")
        #expect(body["action"]?["sourceComponentId"]?.string == "go")
        #expect(body["data"]?["note"]?.string == "Hi")
        #expect(body["place"]?["messageId"]?.string == "m")
    }

    /// All of a surface's pictures go one after the other, but for signs and what's in a button.
    @Test func goesThroughItsPictures() throws {
        let surface = try surface(
            Server(),
            """
            {"createSurface":{"surfaceId":"s","components":[
            {"id":"root","component":"Column","children":["one","sign","tabs","go"]},
            {"id":"one","component":"Image","url":"thread-storage:one.png","description":"One"},
            {"id":"sign","component":"Image","url":"thread-storage:sign.png","variant":"icon"},
            {"id":"tabs","component":"Tabs","tabs":[{"title":"A","child":"words"},{"title":"B","child":"both"}]},
            {"id":"words","component":"Text","text":"Words"},
            {"id":"both","component":"Compare","before":{"url":"thread-storage:old.png","label":"Old"},
            "after":{"url":"thread-storage:new.png","label":"New"}},
            {"id":"go","component":"Button","child":"in","action":{"event":{"name":"go"}}},
            {"id":"in","component":"Image","url":"thread-storage:in.png"}]}}
            """)
        let slides = surface.slides(at: "row")
        #expect(slides.map(\.title) == ["One", "Old", "New"])
        #expect(Set(slides.map(\.id)).count == 3)
    }

    /// A page with a film on it is no film, and opens as before.
    @Test func hasFilmsAndModelsAmongThem() throws {
        let surface = try surface(
            Server(),
            """
            {"createSurface":{"surfaceId":"s","components":[
            {"id":"root","component":"Column","children":["tour","lamp","page"]},
            {"id":"tour","component":"Video","url":"thread-storage:tour.mp4","description":"The tour"},
            {"id":"lamp","component":"Model","url":"thread-storage:lamp.glb","description":"The lamp"},
            {"id":"page","component":"Video","url":"https://example.com/watch?v=1"}]}}
            """)
        let slides = surface.slides(at: "row")
        #expect(slides.map(\.showing) == [.film, .model])
        #expect(slides.map(\.title) == ["The tour", "The lamp"])
    }

    @Test func sendsAnotherAnswerAfterAChange() async throws {
        let server = Server()
        server.answers[Self.sendPath] = #"{"delivery":"queued","sent":null}"#
        let surface = try surface(server)
        surface.tap(try part("go", of: surface))
        try await settle(surface)
        #expect(surface.remark == .waits && !surface.isTouched)
        surface.agentIsDone()
        #expect(surface.remark == nil)

        let note: DataBinding<String> = try #require(try part("note", of: surface).dataBinding(for: "value"))
        note.set("Later")
        #expect(surface.deliveries.isEmpty && surface.isTouched)
        #expect(try part("note", of: surface).string(for: "value") == "Later")
    }

    @Test func saysWhyNothingWasSent() async throws {
        let server = Server()
        let surface = try surface(server)
        surface.tap(try part("go", of: surface))
        try await settle(surface)
        #expect(surface.remark == .failed && surface.deliveries.isEmpty)
        server.answers[Self.sendPath] = #"{"delivery":"archived","sent":null}"#
        surface.tap(try part("go", of: surface))
        try await settle(surface)
        #expect(surface.remark == .isArchived && surface.deliveries.isEmpty)
    }

    @Test func showsWhatWasSentBefore() async throws {
        let server = Server()
        server.answers["plugins/a2ui/rpc/sent"] =
            #"{"sent":[{"component":"go","words":"Send it","at":1,"data":{"note":"Before"}}]}"#
        let surface = try surface(server)
        await surface.restore()
        #expect(surface.deliveries["go"] == .sent && !surface.isTouched)
        #expect(try part("note", of: surface).string(for: "value") == "Before")
    }

    @Test func hasNoFieldForASecret() throws {
        let source = Self.form.replacing(#""label":"Note""#, with: #""label":"Note","variant":"obscured""#)
        let text = try SurfaceText(source, check: SurfaceCatalog.check)
        #expect(text.hasMissing && !text.kinds.contains("TextField"))
        let surface = try surface(Server(), source)
        #expect(surface.root?.children(for: "children").contains { $0.id == "note" && $0.state == .resolved } == false)
    }

    @Test func forgetsOldHeights() {
        func place(_ index: Int) -> SurfacePlace { .init(threadID: "t", messageID: "m", index: index) }
        var heights = SurfaceHeights()
        for index in 0...SurfaceHeights.most { heights[place(index)] = Double(index) }
        heights[place(1)] = 5
        #expect(heights[place(0)] == nil && heights[place(1)] == 5)
        #expect(heights[place(SurfaceHeights.most)] == Double(SurfaceHeights.most) && heights[nil] == nil)
    }

    @Test func findsOnlyItsOwnPictures() throws {
        let surface = try surface(Server())
        #expect(
            surface.source("thread-storage:a b.png") == nil
                && surface.source("thread-storage:shots/a.png")
                    == "bb-api:threads/thr_abcd/thread-storage/files/shots/a.png")
        #expect(surface.source("workspace:a.png") == nil && surface.source("file:///etc/hosts") == nil)
    }
}

/// A surface comes to rest: it's as high as what's in it, whatever there's room for, and
/// doesn't go to and fro. See `FoldedTests`.
@MainActor
struct SurfaceHeightTests {
    private final class Heights { var all: [Double] = [] }

    private func heights(of file: String, width: Double) async throws -> [Double] {
        let model = AppModel(
            defaults: UserDefaults(suiteName: "SurfaceTests")!,
            credentials: CredentialStore(service: "SurfaceTests"))
        let profile = ServerProfile(
            id: "p", label: "P", serverURL: URL(string: "http://127.0.0.1:9")!, mode: .direct)
        let conversation = Conversation(
            threadID: "thr_a", projectID: nil, session: model.session(for: profile))
        let source = try SurfaceTests.text(of: file)
        let surface = try SurfaceModel(
            SurfaceText(source, check: SurfaceCatalog.check), place: nil, environmentID: nil
        ) { _ in throw URLError(.cannotConnectToHost) }
        let heights = Heights()
        let staged = try StagedWindow(size: CGSize(width: width, height: 900))
        staged.window.rootViewController = UIHostingController(
            rootView: ScrollView {
                SurfaceView(surface: surface)
                    .onGeometryChange(for: Double.self) { $0.size.height } action: { heights.all.append($0) }
                    .padding(20)
            }
            .environment(\.threadColumn, ThreadColumn(in: width))
            .environment(conversation)
            .environment(model))
        staged.window.isHidden = false
        // The first layout may take a while; what counts is what comes after it.
        for _ in 0..<300 where heights.all.isEmpty { try await Task.sleep(for: .milliseconds(100)) }
        try await Task.sleep(for: .milliseconds(600))
        return heights.all
    }

    /// A card's text has none.
    @Test func needsNoThreadAroundIt() async throws {
        let source = try SurfaceTests.text(of: "form.a2ui.json")
        let staged = try StagedWindow(size: CGSize(width: 390, height: 600))
        var height = 0.0
        staged.window.rootViewController = UIHostingController(
            rootView: MessageTextView(text: MessageText("Look:\n```a2ui\n\(source)\n```"))
                .onGeometryChange(for: Double.self) { $0.size.height } action: { height = $0 }
                .environment(
                    AppModel(
                        defaults: UserDefaults(suiteName: "SurfaceTests")!,
                        credentials: CredentialStore(service: "SurfaceTests"))))
        staged.window.isHidden = false
        for _ in 0..<300 where height <= 20 { try await Task.sleep(for: .milliseconds(100)) }
        #expect(height > 20)
    }

    @Test(arguments: ["report", "form", "options", "compare", "template", "calculator"], [390.0, 820.0])
    func comesToRest(sample: String, width: Double) async throws {
        let heights = try await heights(of: "\(sample).a2ui.json", width: width)
        #expect((1...4).contains(heights.count), "\(heights)")
        #expect((heights.last ?? 0) > 40)
    }
}
