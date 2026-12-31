import SwiftUI
import Testing
import UIKit

@testable import BBVision

@MainActor
struct ConversationViewTests {
    private let staged: StagedWindow
    private var window: UIWindow { staged.window }
    private let conversation: Conversation
    private let host: UIHostingController<AnyView>
    private let model: AppModel

    init() throws {
        staged = try StagedWindow(size: CGSize(width: 400, height: 600))
        model = AppModel(
            defaults: UserDefaults(suiteName: "ConversationViewTests")!,
            credentials: CredentialStore(service: "ConversationViewTests"))
        let profile = ServerProfile(
            id: "p", label: "P", serverURL: URL(string: "http://127.0.0.1:9")!, mode: .direct)
        conversation = Conversation(
            threadID: "thr_a", projectID: nil, session: model.session(for: profile))
        host = UIHostingController(rootView: AnyView(EmptyView()))
        lay(footer: 80)
        window.rootViewController = host
        window.isHidden = false
    }

    /// On the Mac each entry has a view to itself, which works here as well.
    private func lay(footer: Double, apart: Bool = false, column: ThreadColumn = .init()) {
        host.rootView = AnyView(
            ConversationView(conversation: conversation)
                .environment(\.threadColumn, column)
                .environment(\.entriesStandApart, apart)
                .safeAreaBar(edge: .bottom, spacing: 0) { Color.clear.frame(height: footer) }
                .environment(conversation).environment(model))
    }

    private static func answer(_ id: String, lines: Int = 9, words: Int = 1) -> String {
        let line = Array(repeating: "A line of \(id).", count: words).joined(separator: " ")
        let text = Array(repeating: line, count: lines).joined(separator: "\\n\\n")
        return """
            {"kind":"answer","id":"\(id)","startedAt":1,"text":"\(text)",
             "attachments":{"images":[],"files":[]},"isLive":false,"messageSeq":1,"seqEnd":1}
            """
    }

    /// A line that opens.
    private static func line(_ id: String, lines: Int, isOpen: Bool) -> String {
        let text = Array(repeating: "A line of \(id).", count: lines).joined(separator: "\\n\\n")
        return """
            {"kind":"notice","id":"\(id)","sort":"system","startedAt":1,"messageSeq":2,
             "from":null,"automationId":null,
             "title":{"segments":[],"notes":[],"tone":"default","path":null,"plain":"B"},"text":"\(text)",
             "attachments":{"images":[],"files":[]},"isOpen":\(isOpen)}
            """
    }

    private func show(
        _ order: [String]?, _ rows: [String], isOpening: Bool = false, isWorking: Bool = false
    ) async throws {
        let ids = try order.map { String(decoding: try JSONEncoder().encode($0), as: UTF8.self) }
        let json = """
            {"order":\(ids ?? "null"),"rows":[\(rows.joined(separator: ","))],
             "working":\(isWorking ? #"{"label":"Working","details":null,"startedAt":1}"# : "null"),"hasOlder":false,"requests":[]}
            """
        conversation.show(
            try JSONDecoder().decode(TimelineEngine.Update.self, from: Data(json.utf8)),
            isOpening: isOpening)
        try #require(await soon { found != nil }, "Nothing is laid out")
        await settle()
    }

    /// Until nothing has moved for a while, as many tests begin at once and the first ones
    /// are slow.
    private func settle() async {
        await rest { found.map { [$0.contentSize.height, $0.contentOffset.y] } ?? [] }
    }

    private func showFour() async throws {
        try await show(["a", "b", "c", "d"], ["a", "b", "c", "d"].map { Self.answer($0) })
        // Many tests begin at once, and then the first layout takes its time.
        #expect(try await soon { try abs(below) < 2 })
        await settle()
    }

    private var found: UIScrollView? {
        var views: [UIView] = [window]
        var found: UIScrollView?
        while let view = views.popLast() {
            if let scroll = view as? UIScrollView, scroll.contentSize.height > 700 { found = scroll }
            views += view.subviews
        }
        return found
    }

    /// Whether a conversation that was there is gone, however long it was.
    private var isGone: Bool {
        var views: [UIView] = [window]
        while let view = views.popLast() {
            if view is UIScrollView { return false }
            views += view.subviews
        }
        return true
    }

    private var scroll: UIScrollView { get throws { try #require(found) } }

    /// How far the end is below what shows.
    private var below: Double {
        get throws {
            let scroll = try scroll
            return scroll.contentSize.height + scroll.adjustedContentInset.bottom
                - scroll.contentOffset.y - scroll.bounds.height
        }
    }

    private func scrollUp(by distance: Double) async throws {
        let scroll = try scroll
        scroll.setContentOffset(
            CGPoint(x: 0, y: scroll.contentOffset.y - distance), animated: false)
        await settle()
    }

    /// The button has its place from 460 to 500.
    @Test(arguments: [(432.0, 0.0), (440.0, 68.0), (480.0, 28.0), (508.0, 0.0)])
    func theButtonKeepsOffTheLine(_ top: Double, _ lift: Double) {
        let line = CGRect(x: 20, y: top, width: 360, height: 20)
        #expect(EndButton.lift(from: 500, off: line) == lift)
    }

    @Test(arguments: [false, true]) func staysAtTheEndWhileItGrows(apart: Bool) async throws {
        lay(footer: 80, apart: apart)
        try await showFour()
        #expect(try abs(below) < 2)
        try await show(["a", "b", "c", "d", "e"], [Self.answer("e")])
        #expect(try abs(below) < 2)
        try await show(nil, [Self.answer("e", lines: 12)])
        #expect(try abs(below) < 2)
        try await show(["a", "b", "c", "d"], [])
        #expect(try abs(below) < 2)
    }

    @Test func staysAtTheEndWhileTheRoomChanges() async throws {
        try await showFour()
        lay(footer: 200)
        await settle()
        #expect(try abs(below) < 2)
        window.frame.size.height = 400
        await settle()
        #expect(try abs(below) < 2)
        window.frame.size.height = 600
        lay(footer: 80)
        await settle()
        #expect(try abs(below) < 2)
    }

    /// Under the bars of a screen, UIKit moves things along with the insets.
    @Test func staysAtTheEndInAFullScreen() async throws {
        window.frame = try #require(window.windowScene).effectiveGeometry.coordinateSpace.bounds
        let order = (0..<30).map { "row-\($0)" }
        try await show(order, order.map { Self.answer($0) })
        for footer in [140.0, 98, 156, 142, 186, 60] {
            lay(footer: footer)
            await settle()
            #expect(try abs(below) < 2, "with \(footer) below")
        }
    }

    @Test(arguments: [false, true]) func leavesThePersonWhereTheyRead(apart: Bool) async throws {
        lay(footer: 80, apart: apart)
        try await showFour()
        try await scrollUp(by: 300)
        let offset = try scroll.contentOffset.y
        try await show(["a", "b", "c", "d", "e"], [Self.answer("e")])
        #expect(try abs(scroll.contentOffset.y - offset) < 2)

        // Nor does what comes in above move it.
        let distance = try below
        try await show(["x", "y", "a", "b", "c", "d", "e"], [Self.answer("x"), Self.answer("y")])
        #expect(try abs(below - distance) < 2)
        #expect(try scroll.contentOffset.y > offset + 100)
    }

    /// Whether it's known of each entry how high it is, if no other test has had it.
    private func hasLearnedAll() -> Bool {
        let size = DynamicTypeSize(host.traitCollection.preferredContentSizeCategory) ?? .large
        let ruler = RowRuler(.init(ThreadColumn(), size))
        return conversation.entries.allSatisfy {
            let key = RowHeights.Key(thread: conversation.threadID, entry: $0.id, setting: ruler.setting)
            return RowHeights.height(key, guess: ruler.height(of: $0.row)) != nil
        }
    }

    /// Of a long thread only what's near is made, and the rest has the room it needs.
    @Test(arguments: [false, true]) func letsGoOfWhatIsFar(apart: Bool) async throws {
        lay(footer: 80, apart: apart)
        // What one of the two learns, the other knows.
        let order = (apart ? 540..<580 : 500..<540).map { "row-\($0)" }
        try await show(order, order.map { Self.answer($0) })
        // One after the other is made to learn how high it is, and let go of again.
        #expect(try await soon { try hasLearnedAll() && scroll.contentSize.height > 9000 && !draws(in: far) })
        // They all get their room at once, up to 1.65 s later.
        try await rest(looks: 50) { try scroll.contentSize.height }
        let height = try scroll.contentSize.height
        #expect(try abs(below) < 2)

        // Wherever the person goes, it's there right away, and nothing moves.
        for part in [0.6, 0.2, 0, 0.9] {
            let place = CGPoint(x: 0, y: height * part)
            try scroll.setContentOffset(place, animated: false)
            await frames(4)
            #expect(try draws(in: scroll.bounds), "Nothing shows at \(part)")
            await settle()
            #expect(try abs(scroll.contentOffset.y - place.y) < 1, "It moves at \(part)")
            #expect(try abs(scroll.contentSize.height - height) < 1)
        }
    }

    // MARK: - The system's scroll bar

    /// What a thread is made of: words of the person, steps, pictures and long answers.
    private static func row(_ index: Int) -> String {
        let words = "The lamp in the harbour stays lit until the last boat is back, and nobody asks who pays for it. "
        let text = Array(repeating: String(repeating: words, count: 2 + index % 4), count: 1 + index % 5)
            .joined(separator: "\\n\\n")
        let empty = #""attachments":{"images":[],"files":[]}"#
        return switch index % 3 {
        case 0:
            """
            {"kind":"run","id":"row-\(index)","startedAt":1,"isLive":false,
             "pictures":[\(index % 2 == 0 ? "" : #"{"id":"p","path":"/a/b.png"}"#)],
             "calls":[{"id":"c","title":"ls","isCommand":true,"detail":null,"glyph":"terminal","tint":null,
              "state":"done","note":null,"startedAt":1,"endedAt":2,"added":0,"removed":0,"hasContent":false,
              "ports":[],"version":"1"}]}
            """
        case 1:
            """
            {"kind":"user","id":"row-\(index)","startedAt":1,"text":"\(text)","mentions":[],\(empty),
             "label":null,"isPending":false,"isEditable":false,"messageSeq":\(index)}
            """
        default:
            """
            {"kind":"answer","id":"row-\(index)","startedAt":1,"text":"\(text)",\(empty),
             "isLive":false,"messageSeq":\(index),"seqEnd":1}
            """
        }
    }

    private struct Glance: Equatable {
        let height, below, bar: Double
    }

    /// How long the thread is, how far from its end one is and where the bar shows, whenever any
    /// of it has changed: until it has learned its length and a bit longer, or for some time.
    private func watch(for time: Duration? = nil) async throws -> [Glance] {
        let scroll = try scroll
        let bar = try #require(
            scroll.subviews.first {
                String(describing: type(of: $0)).contains("ScrollIndicator") && $0.frame.height > $0.frame.width
            })
        var glances: [Glance] = []
        var end = ContinuousClock.now + (time ?? .seconds(40))
        while ContinuousClock.now < end {
            let now = Glance(height: scroll.contentSize.height, below: try below, bar: bar.frame.maxY - scroll.bounds.minY)
            if glances.last != now {
                if time == nil, let last = glances.last, last.height != now.height {
                    end = min(end, .now + .seconds(1.5))
                }
                glances.append(now)
            }
            try await Task.sleep(for: .milliseconds(8))
        }
        return glances
    }

    /// The thread learns how high its entries are while nobody does anything, and the bar went
    /// up and down with each. The bar is a view in the content, so it's off if it stays behind.
    @Test(arguments: [false, true]) func leavesTheBarAloneWhileItLearns(apart: Bool) async throws {
        window.frame.size.width = 390
        lay(footer: 80, apart: apart, column: ThreadColumn(in: 390))
        // What one of the two learns, the other knows.
        let rows = apart ? 200..<260 : 0..<60
        try await show(rows.map { "row-\($0)" }, rows.map(Self.row))
        #expect(try await soon { try abs(below) < 2 })
        let first = try await watch()
        let last = try #require(first.last)
        #expect(first.allSatisfy { abs($0.below) < 2 && abs($0.bar - last.bar) < 1.5 }, "\(first)")
        #expect(Set(first.map(\.height)).count <= 2, "It has its length in one step: \(first)")
        // What it's guessed to be is close to what it is.
        #expect(try abs(#require(first.first).height / last.height - 1) < 0.03, "\(first)")

        // Whoever comes back finds it as it was, also further up.
        host.rootView = AnyView(EmptyView())
        #expect(await soon { isGone })
        lay(footer: 80, apart: apart, column: ThreadColumn(in: 390))
        #expect(await soon { found != nil })
        #expect(try await soon { try abs(below) < 2 })
        try await scrollUp(by: 4000)
        let again = try await watch(for: .seconds(2))
        #expect(again.allSatisfy { abs($0.height - last.height) < 2 }, "\(last) then \(again)")
    }

    /// What's long folds a step after it was laid out. With the Mac busy just then, the thread
    /// took it for as high as all of it, and was too long until somebody came by.
    @Test func waitsForWhatIsLongToFold() async throws {
        window.frame.size.width = 390
        lay(footer: 80, apart: true, column: ThreadColumn(in: 390))
        // Long words of the person, and below them enough to have them far from view.
        let long = (600..<690).filter { $0 % 3 == 1 && $0 % 5 > 2 }
        let ids = long.map { "row-\($0)" }
        let rest = (690..<702).map { "row-\($0)" }
        let size = DynamicTypeSize(host.traitCollection.preferredContentSizeCategory) ?? .large
        let setting = RowRuler.Setting(ThreadColumn(in: 390), size)
        let ruler = RowRuler(setting)
        func height(_ id: String) -> Double? {
            conversation.entries.first { $0.id == id }.flatMap {
                RowHeights.height(
                    .init(thread: conversation.threadID, entry: id, setting: setting), guess: ruler.height(of: $0.row))
            }
        }
        var heldUp: Set<String> = []
        var isOver = false
        /// Runs with each turn of the main thread, which for some of them is between the two steps.
        func holdUp() {
            guard !isOver else { return }
            for id in ids where !heldUp.contains(id) && height(id) ?? 0 > 420 {
                heldUp.insert(id)
                Thread.sleep(forTimeInterval: 0.2)
            }
            CFRunLoopPerformBlock(CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue) {
                MainActor.assumeIsolated { holdUp() }
            }
            CFRunLoopWakeUp(CFRunLoopGetMain())
        }
        defer { isOver = true }
        holdUp()
        try await show(ids + rest, long.map(Self.row) + rest.map { Self.answer($0) })
        #expect(
            await soon { ids.allSatisfy { height($0) ?? .infinity < 420 } },
            "\(ids.map(height)), held up at \(heldUp)")
    }

    /// The same for who stopped further up: neither the words nor the bar move.
    @Test func leavesWhoReadsAloneWhileItLearns() async throws {
        window.frame.size.width = 390
        lay(footer: 80, column: ThreadColumn(in: 390))
        let ids = (100..<160).map { "row-\($0)" }
        try await show(ids, (100..<160).map(Self.row))
        #expect(try await soon { try abs(below) < 2 })
        try scroll.contentOffset.y -= 1500
        await frames(3)
        let glances = try await watch()
        let last = try #require(glances.last)
        #expect(glances.allSatisfy { abs($0.below - last.below) < 2 && abs($0.bar - last.bar) < 2 }, "\(glances)")
        #expect(Set(glances.map(\.height)).count == 2, "It learned nothing, or bit by bit: \(glances)")
    }

    /// Before anyone comes, one entry is made after the other, and only those they'll see.
    @Test func isMadeReadyBitByBit() async throws {
        // The view that's there knows already how it began.
        host.rootView = AnyView(EmptyView())
        #expect(await soon { isGone })
        conversation.waits = true
        lay(footer: 80, apart: true)
        let order = (0..<40).map { "row-\($0)" }
        try await show(order, order.map { Self.answer($0) })
        #expect(try await soon { try draws(in: scroll.bounds) && abs(below) < 2 })
        await settle()
        #expect(stands.count < 12, "\(stands.count) are made")
        conversation.waits = false
        await frames(3)
        #expect(try draws(in: scroll.bounds) && abs(below) < 2)
    }

    /// What the person wrote into an entry keeps it, and those before it as well.
    @Test func knowsWhatWasWritten() async throws {
        try await showFour()
        let sight = RowSight()
        let place = sight.place(of: conversation.entries[0])
        let (page, sheet) = (UUID(), UUID())
        place.hold(sheet, true)
        #expect(!sight.hasWriting)
        place.hold(page, true, hasWriting: true)
        place.hold(sheet, false)
        #expect(sight.hasWriting)
        place.hold(page, false)
        #expect(!sight.hasWriting)
    }

    /// Where words on the screen begin and end there, by the layer they're drawn in. What's
    /// folded is there as well, but nobody sees it.
    private func words() throws -> [ObjectIdentifier: (layer: CALayer, place: ClosedRange<Double>)] {
        let scroll = try scroll
        let seen = CGRect(x: 0, y: scroll.bounds.minY, width: scroll.bounds.width, height: scroll.bounds.height - 80)
        var words: [ObjectIdentifier: (layer: CALayer, place: ClosedRange<Double>)] = [:]
        func look(at layer: CALayer, in part: CGRect) {
            let frame = layer.convert(layer.bounds, to: scroll.layer)
            let part = layer.mask == nil ? part : part.intersection(frame)
            if layer.contents != nil, frame.width > 40, frame.height > 8, frame.intersects(part) {
                words[ObjectIdentifier(layer)] = (layer, frame.minY - seen.minY...frame.maxY - seen.minY)
            }
            for inner in layer.sublayers ?? [] { look(at: inner, in: part) }
        }
        look(at: scroll.layer, in: seen)
        return words
    }

    /// In another width everything has another height, also what's only room by now. That's
    /// learned bit by bit, while the person already goes on, and in steps so large that what
    /// comes into view isn't known yet.
    @Test(arguments: [false, true]) func keepsWhatIsReadWhereItIsAsWhatIsAboveGrows(apart: Bool) async throws {
        window.frame.size.width = 390
        lay(footer: 80, apart: apart, column: ThreadColumn(in: 390))
        // What one of the two learns, the other knows.
        let rows = apart ? 407..<467 : 307..<367
        try await show(rows.map { "row-\($0)" }, rows.map(Self.row))
        #expect(try await soon { try abs(below) < 2 })
        try scroll.contentOffset.y -= 1000
        await frames(12)
        window.frame.size.width = 700
        lay(footer: 80, apart: apart, column: ThreadColumn(in: 700))
        await frames(9)

        let step = 400.0
        var compared = 0
        for index in 0..<15 {
            let before = try words()
            try scroll.contentOffset.y -= step
            // As much as is learned meanwhile, however slow the Mac is.
            if index % 5 == 4 { try await Task.sleep(for: .seconds(2)) } else { await frames(3) }
            for (id, word) in try words() {
                guard let old = before[id]?.place else { continue }
                compared += 1
                let ways = (word.place.lowerBound - old.lowerBound, word.place.upperBound - old.upperBound)
                #expect(
                    abs(ways.0 - step) < 2 || abs(ways.1 - step) < 2,
                    "Step \(index): from \(old) to \(word.place)")
            }
        }
        #expect(compared > 5)
    }

    /// With every step SwiftUI goes through all that's in the window, so of the entries that
    /// are made only those near what shows may be there.
    @Test func hasOnlyWhatIsNearInTheWindow() async throws {
        lay(footer: 80, apart: true)
        let order = (0..<40).map { "row-\($0)" }
        try await show(order, order.map { Self.answer($0) })
        #expect(try await soon { try stands.count > 8 && abs(below) < 2 })
        let screen = try scroll.bounds.height
        // They stay for a moment after they were made, and go with the next step.
        #expect(
            try await soon {
                try scroll.contentOffset.y -= 1
                let near = try scroll.bounds.insetBy(dx: 0, dy: -1.5 * screen - 1)
                return try stands.filter(\.isShown).allSatisfy { try frame(of: $0).intersects(near) }
            })
        #expect(stands.count > 8)
        #expect(stands.contains { !$0.isShown })

        // They are back before one sees them.
        for _ in 0..<12 {
            let scroll = try scroll
            scroll.contentOffset.y -= screen / 2
            let seen = scroll.bounds
            #expect(try stands.filter { try frame(of: $0).intersects(seen) }.allSatisfy(\.isShown))
            try await Task.sleep(for: .milliseconds(30))
        }
    }

    /// Long enough to be folded, which it only is once it was laid out.
    private static func letter(_ id: String) -> String {
        let text = Array(repeating: "A line of \(id).", count: 30).joined(separator: "\\n\\n")
        return """
            {"kind":"notice","id":"\(id)","sort":"letter","startedAt":1,"messageSeq":2,
             "from":{"threadId":"thr_b","name":"B","did":null},"automationId":null,
             "title":{"segments":[],"notes":[],"tone":"default","path":null,"plain":"B"},"text":"\(text)",
             "attachments":{"images":[],"files":[]},"isOpen":true}
            """
    }

    /// Of all the kinds of text there are, and with a letter that takes another height itself.
    @Test func isAsHighWhenApart() async throws {
        let text = """
            # A heading\\n\\nSome words, and more of them, up to where a new line begins.\\n\\n\
            - one\\n- two\\n    1. three\\n\\n> A quote\\n\\n```swift\\nlet a = 1\\nlet b = 2\\n```\\n\\n\
            | A | B |\\n| - | - |\\n| 1 | 2 |
            """
        let row = Self.answer("a", lines: 1).replacing("A line of a.", with: text)
        try await show(["a", "l", "b"], [row, Self.letter("l"), Self.answer("b", lines: 20)])
        #expect(try await soon { try abs(below) < 2 })
        await settle()
        let height = try scroll.contentSize.height
        lay(footer: 80, apart: true)
        #expect(await soon { !stands.isEmpty })
        await settle()
        let apart = try scroll.contentSize.height
        #expect(abs(apart - height) < 1, "\(apart) instead of \(height)")
    }

    private typealias Stand = UIViewController & RowStand

    private var stands: [any Stand] {
        var views: [UIView] = [window]
        var stands: [any Stand] = []
        while let view = views.popLast() {
            if let stand = view.next as? any Stand { stands.append(stand) }
            views += view.subviews
        }
        return stands
    }

    private func frame(of stand: any Stand) throws -> CGRect {
        try #require(stand.view).convert(stand.view.bounds, to: try scroll)
    }

    /// More than eight screens above what shows.
    private var far: CGRect {
        get throws {
            let seen = try scroll.bounds
            return CGRect(x: 0, y: 0, width: seen.width, height: max(1, seen.minY - 8 * seen.height))
        }
    }

    /// Whether there are words in this part of the conversation.
    private func draws(in part: CGRect) throws -> Bool {
        let scroll = try scroll
        func isDrawn(_ layer: CALayer) -> Bool {
            layer.contents != nil && layer.convert(layer.bounds, to: scroll.layer).intersects(part)
                || (layer.sublayers ?? []).contains(where: isDrawn)
        }
        return isDrawn(scroll.layer)
    }

    @Test(arguments: [false, true]) func opensWhereItIs(apart: Bool) async throws {
        lay(footer: 80, apart: apart)
        try await showFour()
        let offset = try scroll.contentOffset.y
        try await show(nil, [Self.answer("d", lines: 20)], isOpening: true)
        let opened = try scroll.contentOffset.y
        #expect(abs(opened - offset) < 2)
        // Closed again, nothing empty is left below.
        try await show(nil, [Self.answer("d", lines: 2)], isOpening: true)
        #expect(try abs(below) < 2)
    }

    // MARK: - Unfolding

    private func unfold(_ id: String, lines: Int, isWorking: Bool = false) async throws {
        try await show(
            nil, [Self.line(id, lines: lines, isOpen: true)], isOpening: true, isWorking: isWorking)
        await settle()
    }

    /// It opens downwards, which at the end is behind the message box.
    @Test(arguments: [false, true]) func showsWhatWasUnfoldedAtTheEnd(apart: Bool) async throws {
        lay(footer: 80, apart: apart)
        let rows = ["a", "b", "c"].map { Self.answer($0) }
        try await show(["a", "b", "c", "n"], rows + [Self.line("n", lines: 6, isOpen: false)])
        #expect(try await soon { try abs(below) < 2 })
        let before = try scroll.contentSize.height
        try await unfold("n", lines: 6)
        #expect(try scroll.contentSize.height > before + 100)
        let hidden = try below
        #expect(hidden < 6, "\(hidden) of it are out of sight")
    }

    @Test(arguments: [false, true]) func showsTheBeginningOfWhatIsHigherThanTheScreen(apart: Bool) async throws {
        lay(footer: 80, apart: apart)
        let rows = ["a", "b", "c"].map { Self.answer($0) }
        try await show(["a", "b", "c", "n"], rows + [Self.line("n", lines: 40, isOpen: false)])
        #expect(try await soon { try abs(below) < 2 })
        // The line is 34 high, and nothing else comes before the edge.
        let top = try scroll.contentSize.height - RowSight.edge - 34
        try await unfold("n", lines: 40)
        let seen = try scroll.bounds.minY + scroll.adjustedContentInset.top
        #expect(seen < top && top < seen + 30, "It begins \(top - seen) below the top")
        #expect(try below > 200)
    }

    /// At the end one goes along with what comes in, so also with what one unfolds.
    @Test func showsWhatWasUnfoldedAtTheEndWhileTheAgentWorks() async throws {
        let rows = ["a", "b", "c"].map { Self.answer($0) }
        try await show(
            ["a", "b", "c", "n"], rows + [Self.line("n", lines: 6, isOpen: false)], isWorking: true)
        #expect(try await soon { try abs(below) < 2 })
        try await unfold("n", lines: 6, isWorking: true)
        let hidden = try below
        // The line that says what the agent does comes after it.
        #expect(hidden < 60, "\(hidden) of it are out of sight")
    }

    @Test func staysWhereAllOfItShows() async throws {
        let rows = ["a", "b", "c"].map { Self.answer($0) }
        try await show(["a", "b", "n", "c"], rows + [Self.line("n", lines: 2, isOpen: false)])
        #expect(try await soon { try abs(below) < 2 })
        let offset = try scroll.contentOffset.y
        try await unfold("n", lines: 2)
        #expect(try abs(scroll.contentOffset.y - offset) < 1)
        #expect(try below > 40)
    }

    /// Opened further up it goes down as well, but not while an answer comes in.
    @Test(arguments: [false, true]) func leavesWhoReadsWhileAnAnswerComesIn(isWorking: Bool) async throws {
        let rows = ["a", "b", "c", "d"].map { Self.answer($0) }
        try await show(
            ["a", "b", "n", "c", "d"], rows + [Self.line("n", lines: 12, isOpen: false)], isWorking: isWorking)
        #expect(try await soon { try abs(below) < 2 })
        try await scrollUp(by: 300)
        let offset = try scroll.contentOffset.y
        try await unfold("n", lines: 12, isWorking: isWorking)
        let opened = try scroll.contentOffset.y
        #expect((opened > offset + 20) == !isWorking)
        // What comes in then moves nothing.
        try await show(nil, [Self.answer("d", lines: 14)], isWorking: isWorking)
        #expect(try abs(scroll.contentOffset.y - opened) < 1)
    }

    @Test(arguments: [
        (100.0...200.0, 0.0), (100...500, 0), (400...600, 112), (450...900, 338), (120...900, 8), (50...900, 0),
    ])
    func goesOnlyAsFarAsItHasTo(_ part: ClosedRange<Double>, _ step: Double) {
        #expect(ScrollKeeper.step(toShow: part, in: 100...500) == step)
    }
}
