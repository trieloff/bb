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

    private func lay(footer: Double) {
        host.rootView = AnyView(
            ConversationView(conversation: conversation)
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

    private func show(_ order: [String]?, _ rows: [String], isOpening: Bool = false) async throws {
        let ids = try order.map { String(decoding: try JSONEncoder().encode($0), as: UTF8.self) }
        let json = """
            {"order":\(ids ?? "null"),"rows":[\(rows.joined(separator: ","))],
             "working":null,"hasOlder":false,"requests":[]}
            """
        conversation.show(
            try JSONDecoder().decode(TimelineEngine.Update.self, from: Data(json.utf8)),
            isOpening: isOpening)
        try await settle()
    }

    private func settle() async throws { try await Task.sleep(for: .milliseconds(400)) }

    private func showFour() async throws {
        try await show(["a", "b", "c", "d"], ["a", "b", "c", "d"].map { Self.answer($0) })
        // Many tests begin at once, and then the first layout takes its time.
        for _ in 0..<50 {
            if found != nil, try abs(below) < 2 { break }
            try await Task.sleep(for: .milliseconds(100))
        }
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
        try await settle()
    }

    /// The button has its place from 460 to 500.
    @Test(arguments: [(432.0, 0.0), (440.0, 68.0), (480.0, 28.0), (508.0, 0.0)])
    func theButtonKeepsOffTheLine(_ top: Double, _ lift: Double) {
        let line = CGRect(x: 20, y: top, width: 360, height: 20)
        #expect(EndButton.lift(from: 500, off: line) == lift)
    }

    @Test func staysAtTheEndWhileItGrows() async throws {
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
        try await settle()
        #expect(try abs(below) < 2)
        window.frame.size.height = 400
        try await settle()
        #expect(try abs(below) < 2)
        window.frame.size.height = 600
        lay(footer: 80)
        try await settle()
        #expect(try abs(below) < 2)
    }

    /// Under the bars of a screen, UIKit moves things along with the insets.
    @Test func staysAtTheEndInAFullScreen() async throws {
        window.frame = try #require(window.windowScene).effectiveGeometry.coordinateSpace.bounds
        let order = (0..<30).map { "row-\($0)" }
        try await show(order, order.map { Self.answer($0) })
        for footer in [140.0, 98, 156, 142, 186, 60] {
            lay(footer: footer)
            try await settle()
            #expect(try abs(below) < 2, "with \(footer) below")
        }
    }

    @Test func leavesThePersonWhereTheyRead() async throws {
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

    /// Of a long thread only what's near is made, and the rest has the room it needs.
    @Test func letsGoOfWhatIsFar() async throws {
        let order = (0..<40).map { "row-\($0)" }
        try await show(order, order.map { Self.answer($0) })
        try await comes { try scroll.contentSize.height > 9000 && abs(below) < 2 && !draws(in: far) }
        let height = try scroll.contentSize.height
        #expect(try abs(scroll.contentSize.height - height) < 1)
        #expect(try abs(below) < 2)

        // Wherever the person goes, it's there right away, and nothing moves.
        for part in [0.6, 0.2, 0, 0.9] {
            let place = CGPoint(x: 0, y: height * part)
            try scroll.setContentOffset(place, animated: false)
            try await Task.sleep(for: .milliseconds(60))
            #expect(try draws(in: scroll.bounds), "Nothing shows at \(part)")
            try await settle()
            #expect(try abs(scroll.contentOffset.y - place.y) < 1, "It moves at \(part)")
            #expect(try abs(scroll.contentSize.height - height) < 1)
        }
    }

    /// In another width everything has another height, also what's only room by now.
    @Test func keepsWhatIsReadWhereItIsAsWhatIsAboveGrows() async throws {
        let order = (0..<40).map { "row-\($0)" }
        try await show(order, order.map { Self.answer($0, lines: 3, words: 40) })
        try await comes { try scroll.contentSize.height > 9000 && abs(below) < 2 && !draws(in: far) }
        try await scrollUp(by: 4000)
        window.frame.size.width = 700
        try await settle()
        let rest = try below
        for _ in 0..<6 {
            try await scrollUp(by: 500)
        }
        #expect(try abs(below - rest - 3000) < 2)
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

    private func comes(_ isSo: () throws -> Bool) async throws {
        for _ in 0..<50 where try !isSo() { try await Task.sleep(for: .milliseconds(100)) }
        #expect(try isSo())
    }

    @Test func opensWhereItIs() async throws {
        try await showFour()
        let offset = try scroll.contentOffset.y
        try await show(nil, [Self.answer("d", lines: 20)], isOpening: true)
        #expect(try abs(scroll.contentOffset.y - offset) < 2)
        // Closed again, nothing empty is left below.
        try await show(nil, [Self.answer("d", lines: 2)], isOpening: true)
        #expect(try abs(below) < 2)
    }
}
