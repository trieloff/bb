import SwiftUI
import Testing
import UIKit

@testable import BBVision

/// What VoiceOver goes to in a view, in its order.
@MainActor
private enum VoiceOver {
    /// SwiftUI says nothing to who asks unless something in the system listens.
    static func listen() {
        guard let library = dlopen("/usr/lib/libAccessibility.dylib", RTLD_NOW),
            let turn = dlsym(library, "_AXSSetAutomationEnabled")
        else { return }
        unsafeBitCast(turn, to: (@convention(c) (Int32) -> Void).self)(1)
    }

    static func stops(in root: NSObject) -> [NSObject] {
        if (root as? UIView)?.isHidden == true || root.accessibilityElementsHidden { return [] }
        if root.isAccessibilityElement { return [root] }
        if let elements = root.accessibilityElements { return elements.compactMap { $0 as? NSObject }.flatMap(stops) }
        let count = root.accessibilityElementCount()
        if count > 0, count != NSNotFound {
            return (0..<count).compactMap { root.accessibilityElement(at: $0) as? NSObject }.flatMap(stops)
        }
        return (root as? UIView)?.subviews.flatMap(stops) ?? []
    }
}

extension NSObject {
    fileprivate var isHeading: Bool { accessibilityTraits.contains(.header) }
    @MainActor
    fileprivate var actionNames: [String] { (accessibilityCustomActions ?? []).map(\.name) }

    @MainActor
    fileprivate func act(_ name: String) -> Bool {
        guard let action = accessibilityCustomActions?.first(where: { $0.name == name }) else { return false }
        if let handler = action.actionHandler { return handler(action) }
        guard let target = action.target as? NSObject else { return false }
        _ = target.perform(action.selector, with: action)
        return true
    }
}

@MainActor
@Suite(.serialized)
struct VoiceOverTests {
    private let staged: StagedWindow
    private let model: AppModel
    private let conversation: Conversation

    init() throws {
        VoiceOver.listen()
        staged = try StagedWindow(size: CGSize(width: 402, height: 800))
        model = AppModel(
            defaults: UserDefaults(suiteName: "VoiceOverTests")!, credentials: CredentialStore(service: "VoiceOverTests"))
        let profile = ServerProfile(
            id: "p", label: "P", serverURL: URL(string: "http://127.0.0.1:9")!, mode: .direct)
        conversation = Conversation(threadID: "thr_a", projectID: nil, session: model.session(for: profile))
    }

    private func show(_ view: some View) {
        staged.window.rootViewController = UIHostingController(
            rootView: view.environment(conversation).environment(model).environment(\.pretendsVoiceOver, true))
        staged.window.isHidden = false
    }

    /// Those there are once it's so.
    private func stops(_ isSo: ([NSObject]) -> Bool) async throws -> [NSObject] {
        var stops: [NSObject] = []
        let areThere = await soon {
            stops = VoiceOver.stops(in: staged.window)
            return isSo(stops)
        }
        if areThere { return stops }
        Issue.record("\(stops.map { "\($0.accessibilityLabel ?? "–") | \($0.accessibilityValue ?? "")" })")
        return stops
    }

    private struct Piece: Identifiable {
        let id: String
        var isLink = false
    }

    @Test func playsARecordingAndTakesItAsAnAnswer() async throws {
        let entry = try CardRecordingTests.question(
            "[]", "[\(CardRecordingTests.option("Door", "/a/1.wav", "recording", 5.2))]")
        var taken: [String] = []
        show(RecordedAnswers(board: ThreadBoard(), entry: entry) { taken.append($0.id) })
        let stops = try await stops { $0.count == 1 }
        #expect(stops.first?.accessibilityLabel == "Recording, Door, 5 seconds")
        let actions = Set(stops.first?.actionNames ?? [])
        #expect(actions.isSuperset(of: ["Take", "Play"]))
        #expect(stops.first?.act("Take") == true && taken == ["Door"])
        #expect(RecordingPlayer.shared.playing == nil)
    }

    @Test func aGalleryIsOneThingToGoThrough() async throws {
        var opened: [String] = []
        let pieces = ["Light", "Dark", "Print"].map { Piece(id: $0) }
        show(
            GalleryStrip(items: pieces, isOneStop: true) { _ in 200 } card: { piece in
                Button(piece.id) {}.frame(width: 200, height: 100)
                    .speaks(
                        SpokenCard(
                            label: piece.id, value: "Large", open: { opened.append(piece.id) },
                            others: [.init(name: "Share \(piece.id)") { opened.append("share") }]))
            }
            .environment(\.threadColumn, ThreadColumn(in: 402)))
        let all = try await stops { $0.first?.accessibilityLabel == "Light" }
        #expect(all.count == 1)
        let strip = try #require(all.first)
        #expect(strip.accessibilityValue == "Large, 1 of 3" && strip.accessibilityTraits.contains(.adjustable))
        #expect(strip.actionNames == ["Share Light"])
        strip.accessibilityIncrement()
        let next = try await stops { $0.first?.accessibilityLabel == "Dark" }
        #expect(next.count == 1 && next.first === strip, "VoiceOver would lose its place")
        #expect(strip.accessibilityValue == "Large, 2 of 3")
        #expect(strip.accessibilityActivate() && opened == ["Dark"])
        #expect(strip.act("Share Dark") && opened == ["Dark", "share"])
        strip.accessibilityIncrement()
        strip.accessibilityIncrement()
        _ = try await stops { $0.first?.accessibilityValue == "Large, 3 of 3" }
    }

    /// Where the cards are answers, each has its buttons, those out of view as well.
    @Test func aStripToChooseFromKeepsItsButtons() async throws {
        let names = (1...7).map { "Design \($0)" }
        show(
            GalleryStrip(items: names.map { Piece(id: $0) }) { _ in 200 } card: { piece in
                Button(piece.id) {}.frame(width: 200, height: 100)
            }
            .environment(\.threadColumn, ThreadColumn(in: 402)))
        let all = try await stops { $0.compactMap(\.accessibilityLabel) == names }
        #expect(all.allSatisfy { $0.accessibilityTraits.contains(.button) })
    }

    @Test func aTableIsReadARowAtATime() async throws {
        show(
            MessageTextView(
                text: MessageText(
                    """
                    | Way | Cost | More |
                    |---|---|---|
                    | Courier | 5 | [Map](https://example.com/map) |
                    | Post |  | None |
                    """))
                .environment(\.threadColumn, ThreadColumn(in: 402)))
        let all = try await stops { $0.first?.accessibilityLabel == "Way, Courier; Cost, 5; More, Map" }
        #expect(all.count == 1 && all.first?.accessibilityValue == "1 of 2")
        #expect(Set(all.first?.actionNames ?? []) == ["Open example.com", "Open large", "Copy table"])
        all.first?.accessibilityIncrement()
        _ = try await stops { $0.first?.accessibilityLabel == "Way, Post; Cost, empty; More, None" }
    }

    @Test func codeIsOneThingThatCanBeCopied() async throws {
        show(
            MessageTextView(text: MessageText("```swift\nlet a = 1\n```"))
                .environment(\.threadColumn, ThreadColumn(in: 402)))
        let all = try await stops { $0.first?.accessibilityLabel == "swift code" }
        #expect(all.count == 1 && all.first?.accessibilityValue == "let a = 1")
        #expect(all.first?.actionNames == ["Copy"])
    }

    private func message(_ id: String, _ text: String) -> String {
        """
        {"kind":"user","id":"\(id)","startedAt":1,"text":"\(text)","mentions":[],"messageSeq":1,
         "attachments":{"images":[],"files":[]},"label":null,"isPending":false,"isEditable":false}
        """
    }

    private func answer(_ id: String, _ text: String) -> String {
        """
        {"kind":"answer","id":"\(id)","startedAt":1,"text":"\(text)",
         "attachments":{"images":[],"files":[]},"isLive":false,"messageSeq":1,"seqEnd":1}
        """
    }

    private func show(_ ids: [String], _ rows: [String]) throws {
        let json = """
            {"order":[\(ids.map { "\"\($0)\"" }.joined(separator: ","))],"rows":[\(rows.joined(separator: ","))],
             "working":null,"hasOlder":false,"requests":[]}
            """
        conversation.show(try JSONDecoder().decode(TimelineEngine.Update.self, from: Data(json.utf8)))
    }

    @Test func aThreadGoesFromTurnToTurn() async throws {
        show(ConversationView(conversation: conversation))
        try show(
            ["a", "b", "c", "d"],
            [
                message("a", "Paint the gate."), answer("b", "# Done\\n\\nIt's green."),
                message("c", "And the shed?"), answer("d", "Tomorrow."),
            ])
        let all = try await stops { $0.contains { $0.accessibilityLabel == "Tomorrow." } }
        let words = ["You: Paint the gate.", "Done", "It's green.", "You: And the shed?", "Tomorrow."]
        #expect(all.compactMap(\.accessibilityLabel) == words)
        let headings = all.filter(\.isHeading).compactMap(\.accessibilityLabel)
        #expect(headings == ["You: Paint the gate.", "Done", "You: And the shed?"])
        #expect(all.first { $0.accessibilityLabel == words[0] }?.actionNames.contains("Copy") == true)
    }

    /// Those that aren't made yet, too, or a jump would end at the last one that is.
    @Test func headingsReachAsFarAsTheThread() async throws {
        show(ConversationView(conversation: conversation))
        let long = Array(repeating: "It took a while, and then some more.", count: 120).joined(separator: " ")
        try show(["z"], [answer("z", "The end.")])
        _ = try await stops { $0.contains { $0.accessibilityLabel == "The end." } }
        let older = (0..<9).flatMap { ["q\($0)", "r\($0)"] }
        let rows = (0..<9).flatMap { [message("q\($0)", "Question \($0)"), answer("r\($0)", long)] }
        try show(older + ["z"], rows)
        let asked = (0..<9).map { "You: Question \($0)" }
        let all = try await stops { $0.filter(\.isHeading).compactMap(\.accessibilityLabel) == asked }
        #expect(all.last?.accessibilityLabel == "The end.")
    }

    @Test func longMessagesSayOnlyHowTheyBegin() throws {
        func read(_ text: String) throws -> UserMessage {
            try JSONDecoder().decode(UserMessage.self, from: Data(message("a", text).utf8))
        }
        #expect(try read("Paint it.\\n\\nThen dry it.").spokenHeading == "You: Paint it.\n\nThen dry it.")
        let list = try read("Do this:\\n\\n- Paint\\n- Dry")
        #expect(!list.isOneStop && list.spokenHeading == "You: Do this: - Paint - Dry")
        #expect(try read(String(repeating: "word ", count: 200)).spokenHeading.hasSuffix("…"))
    }
}

@MainActor
struct ArrivalsTests {
    private func entry(_ id: String, _ kind: Attention.Entry.Kind = .question) -> Attention.Entry {
        Attention.Entry(
            id: id, kind: kind, threadID: "t", projectID: "p", title: "Harbor Coordinator", since: .distantPast,
            text: "Which teal?")
    }

    @Test func aQuestionIsAnnouncedOnce() {
        let desk = AttentionDesk()
        var said: [String] = []
        desk.announce = { said.append($0) }
        func read(_ entries: Attention.Entry...) { desk.receive(Attention(entries: entries), asOf: .now) }
        read(entry("a"))
        #expect(said.isEmpty, "It was there before")
        read(entry("a"), entry("b"))
        read(entry("a"), entry("b"))
        #expect(said == ["Harbor asks: Which teal?"])
        // Taken back, it waits again.
        read(entry("a"))
        read(entry("a"), entry("b"))
        read(entry("a"), entry("b"), entry("s", .stuck), entry("l", .loose), entry("r", .ready))
        #expect(said.count == 1, "\(said)")
        read(entry("a"), entry("c"), entry("k", .secret))
        #expect(said.last == "2 new questions" && said.count == 2)
        desk.receive(nil, asOf: .now)
        read(entry("a"), entry("b"), entry("c"))
        #expect(said.count == 2)
    }
}

@MainActor
struct WithoutColourTests {
    @Test func signsTellWhatColoursDo() {
        let fine = BoxNews.Subject.agents(count: 2, title: "Links", needsYou: false)
        let asking = BoxNews.Subject.agents(count: 2, title: "Links", needsYou: true)
        #expect(fine.plainSymbol == fine.symbol && asking.symbol == fine.symbol)
        #expect(asking.plainSymbol != fine.plainSymbol && asking.spoken == "2 workers, needs you, Links")
    }
}
