import CoreGraphics
import Foundation
import Testing
import UIKit

@testable import BBVision

/// Diagrams as the plugin `fmc` lays them out. `Tests/Diagrams` has what it said to its own examples.
@MainActor
struct DiagramTests {
    private static func sample(_ name: String) throws -> Diagram {
        let file = AppFiles.folder.appending(path: "Tests/Diagrams/\(name).json")
        guard case .drawn(let diagram) = try DiagramStore.read(Data(contentsOf: file)) else { throw CocoaError(.coderInvalidValue) }
        return diagram
    }

    private static func read(_ shapes: String, parts: String = "[]", box: String = "[0,0,100,100]", more: String = "") throws -> Diagram {
        let answer = """
            {"ok":true,"result":{"diagram":{"title":"T","box":\(box),"shapes":[\(shapes)],"parts":\(parts),
             "whole":"the whole diagram","problems":[]\(more)},"why":""}}
            """
        guard case .drawn(let diagram) = try DiagramStore.read(Data(answer.utf8)) else { throw CocoaError(.coderInvalidValue) }
        return diagram
    }

    // MARK: - The answer

    @Test(arguments: [("block", 34, 16), ("er", 47, 26), ("petri", 57, 30)])
    func readsAllOfAnAnswer(name: String, shapes: Int, parts: Int) throws {
        let diagram = try Self.sample(name)
        #expect(diagram.shapes.count == shapes && diagram.parts.count == parts && !diagram.title.isEmpty)
        #expect(diagram.shapes.allSatisfy { $0.part.map(diagram.parts.indices.contains) ?? true })
        #expect(diagram.parts.allSatisfy { ($0.kind == .line) == !$0.points.isEmpty && !$0.on.isEmpty })
        #expect(diagram.parts.allSatisfy { diagram.box.contains($0.box) || $0.box.width == 0 || $0.box.height == 0 })
    }

    @Test func passesOverWhatIsNew() throws {
        let diagram = try Self.read(
            """
            {"kind":"star","x":1},
            {"kind":"rect","x":1,"y":2,"w":30,"h":20,"r":4,"fill":"glitter","stroke":"ink","width":2,"dash":[8,5],"part":0,"new":1},
            {"kind":"path","d":"M0,0 W3","fill":null,"stroke":"ink","width":1,"dash":null,"part":null}
            """, parts: #"[{"kind":"cloud","on":"cloud “A”","id":"a","box":[1,2,30,20],"points":null}]"#, more: #","later":true"#)
        #expect(diagram.shapes.count == 1 && diagram.shapes[0].fill == nil && diagram.shapes[0].part == 0)
        #expect(diagram.parts[0].kind == .other)
        #expect(diagram.part(at: CGPoint(x: 5, y: 5), reach: 1) == 0)
    }

    @Test func saysWhyThereIsNone() throws {
        func answer(_ result: String) throws -> DiagramAnswer {
            try DiagramStore.read(Data(#"{"ok":true,"result":\#(result)}"#.utf8))
        }
        #expect(try answer(#"{"diagram":null,"why":"line 1: expected a node"}"#) == .refused("line 1: expected a node"))
        #expect(throws: (any Error).self) { try answer(#"{"diagram":{"title":"T"},"why":""}"#) }
    }

    @Test func knowsEachRole() {
        #expect(["ink", "paper", "area", "area2"].compactMap(Diagram.Role.init) == [.ink, .paper, .area, .deepArea])
        for hue in ["yellow", "green", "cyan", "blue", "pink", "gray"] {
            #expect(Diagram.Role("tint-\(hue)") != nil && Diagram.Role("name-\(hue)") != nil)
        }
        #expect(Diagram.Role("tint-mauve") == nil && Diagram.Role("glow-blue") == nil)
        // Pale on paper in light, and dark in dark.
        func brightness(_ isDark: Bool) -> Double {
            let parts = DiagramInk(isDark: isDark).colour(.tint(.blue)).components ?? []
            return parts.prefix(3).reduce(0, +) / 3
        }
        #expect(brightness(false) > 0.85 && brightness(true) < 0.3)
    }

    // MARK: - Path data

    @Test func readsEveryLetter() throws {
        let path = try DiagramPath.read("M10,20 L30,20 H50 V-4.5e1 Q60,0 70 20 C70,30,80,40 90,50 A10 10 0 0 1 110,50 Z M0-5.5")
        #expect(path.boundingBoxOfPath.minX == 0 && abs(path.boundingBoxOfPath.maxY - 50) < 0.01)
        #expect(path.boundingBoxOfPath.minY == -45 && path.boundingBoxOfPath.maxX > 100)
        #expect(path.currentPoint == CGPoint(x: 0, y: -5.5))
        // After a move come lines, and a letter counts until the next.
        #expect(try DiagramPath.read("M0,0 10,0 10,10").boundingBoxOfPath == CGRect(x: 0, y: 0, width: 10, height: 10))
        #expect(try DiagramPath.read("M0 0H5 9V1 7").boundingBoxOfPath == CGRect(x: 0, y: 0, width: 9, height: 7))
    }

    /// The bridge where lines cross: on which side it is, and how much of the circle.
    @Test(arguments: [
        ("0 0 1", CGRect(x: 0, y: -5, width: 10, height: 5)), ("0 0 0", CGRect(x: 0, y: 0, width: 10, height: 5)),
        ("0 11", CGRect(x: 0, y: -5, width: 10, height: 5)),
    ])
    func bendsAsItSays(flags: String, box: CGRect) throws {
        let path = try DiagramPath.read("M0,0 A5,5 \(flags) 10,0")
        let found = path.boundingBoxOfPath
        for (one, other) in [(found.minX, box.minX), (found.minY, box.minY), (found.maxX, box.maxX), (found.maxY, box.maxY)] {
            #expect(abs(one - other) < 0.01, "\(found)")
        }
        #expect(abs(path.currentPoint.x - 10) < 0.001 && abs(path.currentPoint.y) < 0.001)
    }

    @Test func drawsTheLargerArc() throws {
        // Three quarters of a circle around (5, 5), and the quarter it leaves.
        let large = try DiagramPath.read("M5,0 A5,5 0 1 0 10,5").boundingBoxOfPath
        #expect(abs(large.minX) < 0.01 && abs(large.maxY - 10) < 0.01)
        let small = try DiagramPath.read("M5,0 A5,5 0 0 1 10,5").boundingBoxOfPath
        #expect(abs(small.minX - 5) < 0.01 && abs(small.maxY - 5) < 0.01)
        // Too small to reach, it's made larger; without any size it's a line.
        #expect(abs(try DiagramPath.read("M0,0 A1,1 0 0 1 10,0").boundingBoxOfPath.minY + 5) < 0.01)
        #expect(try DiagramPath.read("M0,0 A0,0 0 0 1 10,0").boundingBoxOfPath.height == 0)
    }

    @Test(arguments: ["", "L1,1", "M1", "M1,1 L", "M1,1 X2", "M1,1 L2,2 !", "M0,0 A5,5 0 2 1 9,9", "M1,1 Q2,2", "nan"])
    func refusesWhatIsNoPath(data: String) {
        #expect(throws: DiagramPath.Unreadable.self) { try DiagramPath.read(data) }
    }

    // MARK: - What a finger finds

    @Test func findsWhatIsUnderAFinger() throws {
        let diagram = try Self.sample("block")
        func found(_ x: Double, _ y: Double, reach: Double = 10) -> String? {
            diagram.part(at: CGPoint(x: x, y: y), reach: reach).map { diagram.parts[$0].on }
        }
        let desk = try #require(diagram.parts.first { $0.id == "desk" })
        #expect(found(desk.box.midX, desk.box.midY) == "agent “Reservation desk”")
        // Beside it is the agency around it.
        let agency = try #require(diagram.parts.first { $0.kind == .frame })
        #expect(found(agency.box.midX, agency.box.minY + 3, reach: 1) == "agent “Travel agency”")
        #expect(found(diagram.box.maxX + 100, 0) == nil)
        let line = try #require(diagram.parts.first { $0.kind == .line })
        let middle = try #require(line.points.middle)
        #expect(found(middle.x, middle.y + 6) == line.on)
        #expect(found(middle.x, middle.y + 6, reach: 2) == nil)
    }

    @Test func lightsUpBothWaysOfALine() throws {
        let line = { (on: String, y: Int) in
            #"{"kind":"line","on":"\#(on)","id":null,"box":[0,\#(y),50,0],"points":[[0,\#(y)],[50,\#(y)]]}"#
        }
        let diagram = try Self.read("", parts: "[\(line("a", 10)),\(line("a", 14)),\(line("b", 40))]")
        #expect(diagram.part(at: CGPoint(x: 20, y: 15), reach: 8) == 1)
        #expect(diagram.together(with: 1) == [0, 1] && diagram.together(with: 2) == [2])
        #expect([CGPoint(x: 0, y: 0), CGPoint(x: 10, y: 0), CGPoint(x: 10, y: 30)].middle == CGPoint(x: 10, y: 10))
    }

    // MARK: - Widths

    /// An agent may take parts out of a file while somebody writes at one of them.
    @Test func findsAPartAgainInTheNextDiagram() throws {
        func part(_ id: String) -> String { #"{"kind":"box","on":"box “\#(id)”","id":"\#(id)","box":[1,2,30,20],"points":null}"# }
        let diagram = try Self.read("", parts: "[\(part("a")),\(part("b")),\(part("c"))]")
        let (last, all) = (diagram.id(of: .part(2)), diagram.id(of: .whole))
        #expect(diagram.pick(of: last) == .part(2) && diagram.pick(of: all) == .whole)
        let next = try Self.read("", parts: "[\(part("c"))]")
        #expect(next.pick(of: last) == .part(0) && next.pick(of: all) == .whole)
        #expect(next.pick(of: diagram.id(of: .part(1))) == nil)
    }

    @Test func copiesALargeOneSmaller() async throws {
        let diagram = try Self.read("", box: "[0,0,24000,40]")
        let picture = await diagram.copy(DiagramLook(ink: .init(isDark: false), fonts: .current))
        #expect(picture.size.width * picture.scale == 6000 && picture.size.height * picture.scale == 10)
    }

    @Test func measuresTheSignsThatOccur() throws {
        let widths = DiagramWidths(of: "digraph { a [label=\"Käse `x`\n👩‍👩‍👧\"] }", in: .init(isBold: false))
        #expect(Set(widths.text.keys) == Set(widths.bold.keys) && widths.text.count == widths.code.count)
        #expect(widths.text["ä"] != nil && widths.text["👩‍👩‍👧"] != nil && widths.text["Z"] == nil && widths.text["\n"] == nil)
        // It cuts names off with this one.
        #expect(widths.text["…"] != nil)
        let (narrow, wide) = (try #require(widths.text["i"]), try #require(widths.text["p"]))
        #expect(narrow < wide && (0.4...0.8).contains(wide))
        #expect(widths.code["i"] == widths.code["p"], "Code is as wide as it's typed")
        let request = try DiagramStore.request("digraph {}", in: .init(isBold: false))
        let body = try JSONDecoder().decode(JSONValue.self, from: try #require(request.body))
        #expect(request.path == "plugins/fmc/rpc/draw" && body["dot"]?.string == "digraph {}")
        #expect(body["widths"]?["code"]?["{"] != nil)
    }

    // MARK: - Painting

    @Test func paintsInItsColours() async throws {
        let diagram = try Self.read(
            #"{"kind":"rect","x":20,"y":20,"w":60,"h":60,"r":0,"fill":"ink","stroke":null,"width":0,"dash":null,"part":null}"#)
        for isDark in [false, true] {
            let look = DiagramLook(ink: .init(isDark: isDark), fonts: .init(isBold: false))
            let picture = try #require(await diagram.picture(in: CGSize(width: 200, height: 100), scale: 1, look).cgImage)
            #expect(picture.width == 200 && picture.height == 100)
            let (corner, middle) = (try brightness(of: picture, 5, 5), try brightness(of: picture, 100, 50))
            #expect(isDark ? corner < 0.2 && middle > 0.8 : corner > 0.95 && middle < 0.2)
        }
    }

    private func brightness(of picture: CGImage, _ x: Int, _ y: Int) throws -> Double {
        var pixel: [UInt8] = [0]
        let context = try #require(
            CGContext(
                data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 1, space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGImageAlphaInfo.none.rawValue))
        context.draw(picture, in: CGRect(x: -x, y: y - picture.height + 1, width: picture.width, height: picture.height))
        return Double(pixel[0]) / 255
    }

    // MARK: - In a message

    @Test func findsDiagramsInAMessage() {
        let text = MessageText("Look:\n\n```fmc title\ndigraph { a }\n```\n\n~~~FMC\ndigraph { b }\n~~~\n\n```dot\ndigraph { c }\n```")
        #expect(text.blocks.dropFirst() == [.diagram("digraph { a }"), .diagram("digraph { b }"), .code(language: "dot", "digraph { c }")])
        #expect(MessageText("```fmc\ndigraph { a -> ").blocks.last == .unfinishedDiagram("digraph { a -> "))
        #expect(MessageText("```fmc\ndigraph { a }\n```\nand `fmc`").blocks.first == .diagram("digraph { a }"))
    }

    @Test func tellsAFileOfOne() {
        func kind(_ path: String) -> SideFile.Kind { SideFile(place: .storage(environmentID: nil, threadID: nil), path: path).kind }
        #expect(kind("docs/shop.fmc.dot") == .diagram && kind("Shop.FMC.DOT") == .diagram)
        #expect(kind("docs/shop.dot") == .code)
    }

    /// Asked once however often it shows, and there at once the next time, also in another launch.
    @Test func keepsWhatItGot() async throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let answer = try Data(contentsOf: AppFiles.folder.appending(path: "Tests/Diagrams/block.json"))
        let asked = Asked()
        let send: DiagramStore.Send = { _ in
            await asked.add()
            return answer
        }
        let (store, fonts) = (DiagramStore(folder: folder), DiagramFonts(isBold: false))
        #expect(store.known("a", at: "s", in: fonts) == nil && store.room(for: "a", at: "s") == nil)
        async let first = store.answer("a", at: "s", in: fonts, send)
        async let second = store.answer("a", at: "s", in: fonts, send)
        #expect(await first == second)
        #expect(await asked.count == 1)
        #expect(store.known("a", at: "s", in: fonts) != nil)
        let next = DiagramStore(folder: folder)
        #expect(next.room(for: "a", at: "s") == CGSize(width: 346.8, height: 307.9))
        _ = await next.answer("a", at: "s", in: fonts, send)
        #expect(await asked.count == 1)
        _ = await next.answer("b", at: "s", in: fonts, send)
        #expect(await asked.count == 2)
    }

    @Test func leavesTheSourceWithoutThePlugin() async {
        let store = DiagramStore(folder: .temporaryDirectory.appending(path: UUID().uuidString))
        let fonts = DiagramFonts(isBold: false)
        let gone = await store.answer("a", at: "s", in: fonts) { _ in throw ThreadBoard.RequestFailure(status: 404) }
        #expect(gone == .absent)
        #expect(store.known("a", at: "s", in: fonts) == nil, "It may be installed later")
        let away = await store.answer("a", at: "t", in: fonts) { _ in throw URLError(.notConnectedToInternet) }
        #expect(away == nil)
    }

    private actor Asked {
        private(set) var count = 0
        func add() { count += 1 }
    }

    // MARK: - Notes

    @Test func sendsNotesAsThePluginTakesThem() async throws {
        let defaults = try #require(UserDefaults(suiteName: "DiagramTests"))
        defaults.removePersistentDomain(forName: "DiagramTests")
        let notes = DiagramNotes(defaults: defaults)
        let place = DiagramNotes.Place(server: "s", threadID: "thr_demo", file: "docs/shop.fmc.dot")
        notes.write("Two of these ", on: .init(on: "agent “Desk”", name: "desk"), at: place)
        notes.write(" ", on: .init(on: "storage “Offers”", name: "offers"), at: place)
        notes.write("Reads better downwards", on: .init(on: "the whole diagram", name: nil), at: place)
        // They're there in the next launch.
        #expect(DiagramNotes(defaults: defaults)[place].count == 3)

        let request = try DiagramNotes.request(notes[place], title: "Shop", at: place)
        #expect(request.path == "plugins/fmc/rpc/annotate")
        #expect(
            String(decoding: request.body ?? Data(), as: UTF8.self)
                == #"{"file":"docs/shop.fmc.dot","notes":[{"comment":"Two of these","id":"desk","on":"agent “Desk”"},"#
                + #"{"comment":"Reads better downwards","id":null,"on":"the whole diagram"}],"threadId":"thr_demo","title":"Shop"}"#)

        let archived = await notes.send(title: "Shop", at: place) { _ in Data(#"{"ok":true,"result":{"delivery":"archived"}}"#.utf8) }
        #expect(archived == .archived && notes[place].count == 3)
        #expect(await notes.send(title: "Shop", at: place) { _ in throw URLError(.timedOut) } == .failed)
        let sent = await notes.send(title: "Shop", at: place) { _ in Data(#"{"ok":true,"result":{"delivery":"sent"}}"#.utf8) }
        notes.tidy(place)
        #expect(sent == .sent && notes[place].isEmpty)
    }
}
