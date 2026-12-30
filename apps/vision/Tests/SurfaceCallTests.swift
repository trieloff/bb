import A2UICore
import Foundation
import SwiftUI
import Testing
import UIKit

@testable import BBVision

/// What an agent's own functions give, and that none of them can harm the app.
struct SurfaceScriptTests {
    private static var calls: [SurfaceTests.Samples.Call] { (try? SurfaceTests.samples.get().calls) ?? [] }

    private func run(_ code: String, _ input: CoreValue = .null, seconds: Double = 5) async throws -> SurfaceAnswer {
        let call = try #require(SurfaceCall(["code": .string(code), "input": input]))
        return await SurfaceScript().run(call, seconds: seconds)
    }

    /// Of `Math.exp` and the like the last digit may be another.
    private func isAlmost(_ one: JSONValue, _ other: JSONValue) -> Bool {
        switch (one, other) {
        case (.number(let one), .number(let other)): abs(one - other) <= abs(other) * 1e-14
        case (.array(let one), .array(let other)): one.count == other.count && zip(one, other).allSatisfy(isAlmost)
        case (.object(let one), .object(let other)):
            one.count == other.count && one.allSatisfy { key, value in other[key].map { isAlmost(value, $0) } ?? false }
        default: one == other
        }
    }

    @Test(arguments: calls) func givesTheSameAsInTheWebApp(sample: SurfaceTests.Samples.Call) async throws {
        let call = SurfaceCall(sample.args.compactMapValues(\.core))
        let answer = if let call { await SurfaceScript().run(call) } else { SurfaceAnswer.failed }
        if sample.fails == true {
            #expect(answer == .failed)
        } else if case .value(let value) = answer {
            #expect(isAlmost(JSONValue(value), sample.value ?? .null), "\(value)")
        } else {
            Issue.record("It failed")
        }
    }

    @Test func hasTheCalls() { #expect(Self.calls.count > 15) }

    @Test(arguments: [
        "() => { for (;;); }",
        "() => { for (;;) try { null.x } catch {} }",
        "() => /(a+)+b/.test('a'.repeat(60))",
        // Steps without end, in which the engine never asks whether to stop.
        "() => Array.prototype.reverse.call({ length: 2 ** 53 - 1 })",
        "() => Array.prototype.join.call({ length: 2 ** 53 - 1 })",
        "() => { const all = new Uint8Array(3e7); for (;;) all.indexOf(1); }",
        "() => { const all = '[' + '1.25e-7,'.repeat(3e5) + '1]'; for (;;) JSON.parse(all); }",
    ])
    func stopsWhatHasNoEnd(code: String) async throws {
        let start = ContinuousClock.now
        #expect(try await run(code, seconds: 0.2) == .failed)
        #expect(ContinuousClock.now - start < .seconds(5))
        #expect(try await run("() => 1") == .value(1))
    }

    @Test(arguments: [
        "function deeper() { return 1 + deeper(); }",
        "() => { let all = []; for (;;) all = [all, new Array(1000).fill(0)]; }",
        "() => { for (;;) try { const all = []; for (;;) all.push({}); } catch {} }",
        "() => 'x'.repeat(2 ** 29)",
        "() => 'ä'.repeat(262143)",
        // Too deep to be taken apart, by the engine and by the app.
        "() => { let all = []; for (let i = 0; i < 100000; i++) all = [all]; return all; }",
        "() => { let all = []; for (let i = 0; i < 400; i++) all = [all]; return all; }",
        "() => Promise.resolve(1)",
        "() => new Promise(() => {})",
        "() => Atomics.wait(new Int32Array(new SharedArrayBuffer(8)), 0, 0)",
        "() => { throw null; }",
        "(((",
        "",
    ])
    func survivesWhatGoesTooFar(code: String) async throws {
        #expect(try await run(code, seconds: 1) == .failed)
        #expect(try await run("() => 1") == .value(1))
    }

    @Test func leavesNothingBehind() async throws {
        let harm = """
            () => {
              Object.prototype.toJSON = () => "changed";
              Array.prototype.map = JSON.stringify = JSON.parse = () => "changed";
              return 1;
            }
            """
        _ = try await run(harm)
        #expect(try await run("(all) => all.map((one) => one * 2)", [1, 2]) == .value([2, 4]))
    }

    @Test func letsTextsThroughAsTheyAre() async throws {
        let text = "a\u{0}\"\\\u{2028}ä👩‍🚀\n</script>"
        #expect(try await run("(text) => text", .string(text)) == .value(.string(text)))
        #expect(try await run("() => 'x'.repeat(262142)") != .failed)
        #expect(SurfaceCall(["code": .string(String(repeating: " ", count: 32769))]) == nil)
    }

    @Test func takesResultsAsDeepAsTheWebApp() async throws {
        let most = try #require(try SurfaceTests.samples.get().limits["resultDepth"])
        let code = "(depth) => { let all = []; for (let i = 1; i < depth; i++) all = [all]; return all; }"
        #expect(try await run(code, .integer(most)) != .failed)
        #expect(try await run(code, .integer(most + 1)) == .failed)
    }

    @Test func canBeStopped() async throws {
        let call = try #require(SurfaceCall(["code": "() => { for (;;); }"]))
        let script = SurfaceScript()
        let start = ContinuousClock.now
        async let answer = script.run(call)
        try await Task.sleep(for: .milliseconds(50))
        script.stop(within: 0)
        #expect(await answer == .stopped)
        #expect(ContinuousClock.now - start < .seconds(3))
    }

    @Test func manyAtOnceDoNoHarm() async throws {
        await withTaskGroup { group in
            for index in 0..<60 {
                group.addTask {
                    let code = index.isMultiple(of: 2) ? "(n) => n * 2" : "() => { const a = []; for (;;) a.push([a]); }"
                    let call = SurfaceCall(["code": .string(code), "input": .integer(index)])!
                    let answer = await SurfaceScript().run(call, seconds: 2)
                    #expect(answer == (index.isMultiple(of: 2) ? .value(.integer(index * 2)) : .failed))
                }
            }
        }
    }
}

/// How the values come into a surface.
@MainActor
struct SurfaceCallTests {
    private static func source(_ parts: String, data: String = #"{"n":1}"#) -> String {
        #"{"createSurface":{"surfaceId":"s","dataModel":\#(data),"components":[\#(parts)]}}"#
    }

    private static func text(_ id: String, _ code: String, input: String = #"{"@path":"/n"}"#) -> String {
        #"{"id":"\#(id)","component":"Text","text":{"@call":"js","args":{"code":"\#(code)","input":\#(input)}}}"#
    }

    private func surface(
        _ source: String, send: @escaping (ThreadBoard.Request) async throws -> Data = { _ in throw URLError(.cancelled) }
    ) throws -> SurfaceModel {
        try SurfaceModel(
            SurfaceText(source, check: SurfaceCatalog.check),
            place: SurfacePlace(threadID: "thr_abcd", messageID: "m", index: 0), environmentID: nil, send: send)
    }

    private func part(_ id: String, of surface: SurfaceModel) throws -> Node {
        func find(_ node: Node) -> Node? { node.id == id ? node : node.allChildNodes.lazy.compactMap(find).first }
        return try #require(surface.root.flatMap(find))
    }

    private func set(_ path: String, _ value: CoreValue, in surface: SurfaceModel) {
        surface.surface?.dataModel.set(path, value: value)
    }

    private func until(_ isIt: () throws -> Bool) async throws {
        for _ in 0..<2000 where try !isIt() { try await Task.sleep(for: .milliseconds(5)) }
        #expect(try isIt())
    }

    @Test func givesTheResultsOfTheSamples() async throws {
        for sample in try SurfaceTests.samples.get().surfaces {
            guard let results = sample.results else { continue }
            let surface = try surface(SurfaceTests.text(of: sample.file))
            await surface.calls.settle(within: .seconds(10))
            for (place, value) in results {
                let words = place.split(separator: ".").map(String.init)
                #expect(try part(words[0], of: surface).json(words[1]) == value, "\(place)")
            }
        }
    }

    @Test func keepsTheOldValueUntilTheNewOneIsThere() async throws {
        let surface = try surface(Self.source(Self.text("root", "(n) => `${n}!`")))
        #expect(try part("root", of: surface).string(for: "text") == nil)
        await surface.calls.settle(within: .seconds(10))
        let root = try part("root", of: surface)
        #expect(root.string(for: "text") == "1!")
        set("/n", 2, in: surface)
        #expect(root.string(for: "text") == "1!")
        await surface.calls.settle(within: .seconds(10))
        #expect(root.string(for: "text") == "2!")
        #expect(try part("root", of: surface).identity == root.identity)
        #expect(surface.isTouched)
    }

    @Test func endsWithTheLatest() async throws {
        let code = "(n) => { let x = 0; for (let i = 0; i < (n % 2) * 200000; i++) x += i; return `${n}`; }"
        let surface = try surface(Self.source(Self.text("root", code)))
        let root = try part("root", of: surface)
        var seen: [Int] = []
        for number in 1...60 {
            set("/n", .integer(number), in: surface)
            try await Task.sleep(for: .milliseconds(3))
            if let now = root.string(for: "text").flatMap(Int.init), seen.last != now { seen.append(now) }
        }
        await surface.calls.settle(within: .seconds(20))
        #expect(root.string(for: "text") == "60")
        #expect(seen == seen.sorted(), "\(seen)")
    }

    @Test func saysThatACallFailedUntilItWorks() async throws {
        let surface = try surface(
            Self.source(Self.text("root", "(n) => { if (n > 1) throw new Error(); return 'fine'; }")))
        await surface.calls.settle(within: .seconds(10))
        try await until { !surface.calls.isWaiting && !surface.calls.hasFailed }
        set("/n", 2, in: surface)
        try await until { surface.calls.hasFailed }
        #expect(try part("root", of: surface).string(for: "text") == nil)
        set("/n", 1, in: surface)
        try await until { !surface.calls.hasFailed }
        #expect(try part("root", of: surface).string(for: "text") == "fine")
    }

    @Test func saysThatItTakesAWhile() async throws {
        let surface = try surface(Self.source(Self.text("root", "(n) => { for (; n > 1;); return 'fine'; }")))
        await surface.calls.settle(within: .seconds(10))
        #expect(!surface.calls.isSlow)
        set("/n", 2, in: surface)
        try await until { surface.calls.isSlow }
        #expect(try part("root", of: surface).string(for: "text") == "fine")
        set("/n", 0, in: surface)
        try await until { !surface.calls.isSlow && !surface.calls.isWaiting }
    }

    @Test func calculatesNothingWhereNobodyLooks() async throws {
        let surface = try surface(Self.source(Self.text("root", "(n) => `${n}`")))
        surface.calls.isAwake = false
        try await Task.sleep(for: .milliseconds(200))
        #expect(try part("root", of: surface).string(for: "text") == nil && !surface.calls.isSlow)
        surface.calls.isAwake = true
        await surface.calls.settle(within: .seconds(10))
        #expect(try part("root", of: surface).string(for: "text") == "1")
    }

    @Test func goesAlongWithTheSurface() async throws {
        weak var calls: SurfaceCalls?
        do {
            let surface = try surface(Self.source(Self.text("root", "() => { for (;;); }")))
            calls = surface.calls
            try await until { surface.calls.isWaiting }
        }
        try await until { calls == nil }
    }

    /// An object from an agent has its keys in the order they were written in.
    @Test func keepsTheOrderOfKeys() async throws {
        let keys = ["zeta", "alpha", "mid", "beta", "omega", "gamma"]
        let object = "{" + keys.map { #""\#($0)":1"# }.joined(separator: ",") + "}"
        let surface = try surface(
            Self.source(
                #"{"id":"root","component":"Column","children":["a","b"]},"#
                    + Self.text("a", "(all) => Object.keys(all).join()") + ","
                    + Self.text("b", "(all) => Object.keys(all).join()", input: object),
                data: #"{"n":\#(object)}"#))
        await surface.calls.settle(within: .seconds(10))
        #expect(try part("a", of: surface).string(for: "text") == keys.joined(separator: ","))
        #expect(try part("b", of: surface).string(for: "text") == keys.joined(separator: ","))
        let again = SurfaceSource.core(["mid": "x", "new": "y", "zeta": "z"], like: surface.surface?.dataModel.get("/n"))
        #expect(try again?.serialized() == #"{"zeta":"z","mid":"x","new":"y"}"#)
    }

    /// Two that differ in nothing else are still two.
    @Test func tellsOrdersApart() async throws {
        let code = "(all) => Object.keys(all).join()"
        let surface = try surface(
            Self.source(
                #"{"id":"root","component":"Column","children":["a","b"]},"#
                    + Self.text("a", code, input: #"{"x":1,"y":2}"#) + ","
                    + Self.text("b", code, input: #"{"y":2,"x":1}"#)))
        await surface.calls.settle(within: .seconds(10))
        #expect(try part("a", of: surface).string(for: "text") == "x,y")
        #expect(try part("b", of: surface).string(for: "text") == "y,x")
        #expect(surface.surface?.dataModel.get("/") == ["n": 1])
    }

    /// What's made of a value waits for it, also in a list whose items come and go.
    @Test func calculatesWithinOthersAndInLists() async throws {
        let surface = try surface(
            Self.source(
                #"""
                {"id":"root","component":"Column","children":["sum","list"]},
                {"id":"sum","component":"Text","text":{"@call":"js","args":{"code":"(n) => `sum ${n + 1}`","input":
                {"@call":"js","args":{"code":"(all) => all.length","input":{"@path":"/all"}}}}}},
                {"id":"list","component":"List","children":{"path":"/all","componentId":"one"}},
                {"id":"one","component":"Text","text":{"@call":"js","args":{"code":"(n) => { if (n > 2) throw 1; return `no ${n}`; }","input":{"@path":"n"}}}}
                """#, data: #"{"all":[{"n":1},{"n":2},{"n":3}]}"#))
        await surface.calls.settle(within: .seconds(10))
        try await until { try part("sum", of: surface).string(for: "text") == "sum 4" && surface.calls.hasFailed }
        let items = { try part("list", of: surface).children(for: "children").map { $0.string(for: "text") } }
        #expect(try items() == ["no 1", "no 2", nil])
        set("/all", [["n": 2], ["n": 1]], in: surface)
        try await until { try part("sum", of: surface).string(for: "text") == "sum 3" }
        try await until { try items() == ["no 2", "no 1"] && !surface.calls.hasFailed }
    }

    // MARK: - Actions

    private static let button = #"""
        {"id":"root","component":"Column","children":["words","go"]},
        {"id":"words","component":"Text","text":"Go"},
        {"id":"go","component":"Button","child":"words","action":{"event":{"name":"go","context":{"sum":
        {"@call":"js","args":{"code":"(n) => { if (n > 5) throw 1; return n + 1; }","input":{"@path":"/n"}}}}}}}
        """#

    @Test func sendsWhatIsCalculatedForIt() async throws {
        var asked: [JSONValue] = []
        let surface = try surface(Self.source(Self.button)) { request in
            asked.append(try JSONDecoder().decode(JSONValue.self, from: request.body ?? Data()))
            return Data(#"{"ok":true,"result":{"delivery":"sent","sent":null}}"#.utf8)
        }
        let button = try part("go", of: surface)
        surface.tap(button)
        #expect(surface.deliveries["go"] == .sending && asked.isEmpty)
        surface.tap(button)
        try await until { surface.deliveries["go"] == .sent }
        #expect(asked.count == 1 && asked.first?["action"]?["context"]?["sum"] == .number(2))
        set("/n", 9, in: surface)
        surface.tap(button)
        try await until { surface.remark == .failed }
        #expect(asked.count == 1 && surface.deliveries.isEmpty && surface.canTap(button))
        // Someone who goes on right after the tap has still sent it.
        set("/n", 3, in: surface)
        surface.tap(button)
        surface.calls.isAwake = false
        try await until { surface.deliveries["go"] == .sent }
        #expect(asked.last?["action"]?["context"]?["sum"] == .number(4))
    }

    /// Whether it may be sent is known before it is.
    @Test func waitsForItsChecks() async throws {
        var count = 0
        let source = #"""
            {"id":"root","component":"Column","children":["words","go"]},
            {"id":"words","component":"Text","text":"Go"},
            {"id":"go","component":"Button","child":"words","action":{"event":{"name":"go"}},
            "checks":[{"condition":{"@call":"js","args":{"code":"(n) => n < 5","input":{"@path":"/n"}}},"message":"Too many"}]}
            """#
        let surface = try surface(Self.source(source)) { _ in
            count += 1
            return Data(#"{"ok":true,"result":{"delivery":"sent","sent":null}}"#.utf8)
        }
        let button = try part("go", of: surface)
        try await until { surface.canTap(button) }
        set("/n", 9, in: surface)
        surface.tap(button)
        try await until { !surface.canTap(button) }
        try await Task.sleep(for: .milliseconds(100))
        #expect(count == 0 && surface.deliveries.isEmpty)
        set("/n", 2, in: surface)
        surface.tap(button)
        try await until { surface.deliveries["go"] == .sent }
        #expect(count == 1)
        // Another change while it waits.
        set("/n", 3, in: surface)
        surface.tap(button)
        await Task.yield()
        set("/n", 9, in: surface)
        try await until { !surface.canTap(button) && !surface.calls.isWaiting }
        try await Task.sleep(for: .milliseconds(100))
        #expect(count == 1 && surface.deliveries.isEmpty)
    }

    /// Each of a list has its own.
    @Test func sendsWhatIsCalculatedInAList() async throws {
        var asked: [JSONValue] = []
        let source = #"""
            {"id":"root","component":"List","children":{"path":"/all","componentId":"go_1"}},
            {"id":"words","component":"Text","text":"Go"},
            {"id":"go_1","component":"Button","child":"words","action":{"event":{"name":"go","context":{"n":
            {"@call":"js","args":{"code":"(n) => n * 2","input":{"@path":"n"}}}}}},
            "checks":[{"condition":{"@call":"js","args":{"code":"(n) => n > 1","input":{"@path":"n"}}},"message":"Too few"}]}
            """#
        let surface = try surface(Self.source(source, data: #"{"all":[{"n":1},{"n":2}]}"#)) { request in
            asked.append(try JSONDecoder().decode(JSONValue.self, from: request.body ?? Data()))
            return Data(#"{"ok":true,"result":{"delivery":"sent","sent":null}}"#.utf8)
        }
        let items = try #require(surface.root?.children(for: "children"))
        for item in items { surface.tap(item) }
        try await until { surface.deliveries.values.contains(.sent) }
        #expect(items.map(surface.canTap) == [false, false] && surface.deliveries.count == 1)
        #expect(asked.count == 1 && asked.first?["action"]?["context"]?["n"] == .number(4))
    }

    @Test func putsNoAddressTogether() async throws {
        let surface = try surface(
            Self.source(
                #"{"id":"root","component":"Image","url":{"@call":"js","args":{"code":"(all) => all[0]","input":["thread-storage:a.png"]}}}"#))
        #expect(surface.source("thread-storage:a.png") != nil && surface.source("thread-storage:b.png") == nil)
    }

    // MARK: - On the screen

    /// Prints how long it takes from the slider to the new number.
    @Test func staysAsHighWhileASliderMoves() async throws {
        let model = AppModel(
            defaults: UserDefaults(suiteName: "SurfaceTests")!, credentials: CredentialStore(service: "SurfaceTests"))
        let profile = ServerProfile(id: "p", label: "P", serverURL: URL(string: "http://127.0.0.1:9")!, mode: .direct)
        let conversation = Conversation(threadID: "thr_a", projectID: nil, session: model.session(for: profile))
        let surface = try surface(SurfaceTests.text(of: "calculator.a2ui.json"))
        await surface.calls.settle(within: .seconds(10))
        var heights: [Double] = []
        let staged = try StagedWindow(size: CGSize(width: 390, height: 900))
        staged.window.rootViewController = UIHostingController(
            rootView: SurfaceView(surface: surface)
                .onGeometryChange(for: Double.self) { $0.size.height } action: { heights.append($0) }
                .padding(20)
                .environment(\.threadColumn, ThreadColumn(in: 390))
                .environment(conversation)
                .environment(model))
        staged.window.isHidden = false
        try await until { !heights.isEmpty }
        try await Task.sleep(for: .milliseconds(600))
        let height = heights.last
        heights = []

        let end = try part("end", of: surface)
        let years: DataBinding<Double> = try #require(try part("years", of: surface).dataBinding(for: "value"))
        var (toValue, toScreen): ([Duration], [Duration]) = ([], [])
        for step in 0..<200 {
            let before = end.string(for: "text")
            let start = ContinuousClock.now
            years.set(5 + Double(step) / 7)
            while end.string(for: "text") == before, .now - start < .seconds(10) { await Task.yield() }
            toValue.append(.now - start)
            staged.window.layoutIfNeeded()
            CATransaction.flush()
            toScreen.append(.now - start)
            #expect(end.string(for: "text") != before && end.string(for: "text") != nil)
            try await Task.sleep(for: .milliseconds(12))
        }
        // A slow Mac may get to its height only now, but then it stays.
        #expect(Set(heights).count <= 1, "\(heights) after \(height ?? 0)")
        for (name, times) in [("value", toValue), ("screen", toScreen)] {
            let sorted = times.sorted()
            print("From slider to \(name): median \(sorted[100]), slowest 5 % from \(sorted[190])")
        }
    }
}
