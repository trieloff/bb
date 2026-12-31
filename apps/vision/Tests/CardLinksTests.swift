import SwiftUI
import Testing

@testable import BBVision

struct CardLinksTests {
    private static let page = "https://example.com/a"

    private func found(_ text: String, _ links: (Int, Int, String)...) -> [String] {
        CardLinks(links: links.map { .init(at: $0.0, length: $0.1, url: $0.2) })
            .places(in: text).map { String(text[$0.range]) }
    }

    @Test func findsTheWordsOfEachLink() {
        #expect(found("Read the guide", (9, 5, Self.page)) == ["guide"])
        #expect(found("Read the guide", (0, 4, Self.page), (4, 10, "HTTP://example.com")) == ["Read", " the guide"])
        // An emoji counts as many as it has in UTF-16.
        #expect(found("👩‍👩‍👧 guide", (9, 5, Self.page)) == ["guide"])
        #expect(found("To 👩‍👩‍👧", (3, 8, Self.page)) == ["👩‍👩‍👧"])
    }

    @Test func leavesOutWhatDoesNotFit() {
        let text = "👋🏽 there"
        for (at, length) in [(-1, 3), (0, 0), (0, -2), (0, 1), (1, 3), (0, 2), (2, 4), (5, 6), (10, 1), (99, 1), (1, .max), (.max, .max)] {
            #expect(found(text, (at, length, Self.page)) == [], "\(at), \(length)")
        }
        #expect(found("One two", (0, 5, Self.page), (4, 3, Self.page)) == ["One t"], "They overlap")
        #expect(found("One two", (4, 3, Self.page), (0, 3, Self.page)) == ["two"], "They aren't in order")
        #expect(found("", (0, 1, Self.page)) == [])
        for address in ["bbvision://inbox", "bb://threads/a", "javascript:alert(1)", "file:///etc", "example.com", "https://", ""] {
            #expect(found("One", (0, 3, address)) == [], "\(address)")
        }
    }

    @Test func staysInPlaceWithoutTheEmptyStart() throws {
        let links = CardLinks(links: [.init(at: 5, length: 5, url: Self.page)])
        let (text, moved) = try #require(links.trimming("\n 👋 guide \n"))
        #expect(text == "👋 guide")
        #expect(moved.places(in: text).map { String(text[$0.range]) } == ["guide"])
        #expect(links.trimming(" \n") == nil)
    }

    @Test func readsThemWithACardAndWithoutLosingIt() throws {
        func card(_ links: String) throws -> DecisionInbox.Card {
            let json = """
                {"threadId":"t","projectId":"p","title":"T","at":0,"summary":"All is in","summaryLinks":\(links),
                 "items":[{"id":"l0","kind":"loose","text":"Try it","links":\(links),"state":"open"}]}
                """
            return try JSONDecoder().decode(DecisionInbox.Card.self, from: Data(json.utf8))
        }
        let good = #"{"at":0,"length":3,"url":"https://example.com/a"}"#
        let known = try card("[\(good)]")
        #expect(known.summaryLinks?.links.count == 1)
        let entry = known.entry(for: try #require(known.items.first))
        #expect(entry.links.links.count == 1 && entry.detailLinks == known.summaryLinks)
        for (odd, count) in [("null", 0), ("7", 0), (#"{"at":1}"#, 0), ("[]", 0), ("[7,null,{\"at\":0.5},\(good)]", 1)] {
            let card = try card(odd)
            #expect(card.items.map(\.text) == ["Try it"], "\(odd)")
            #expect((card.items.first?.links?.links ?? []).count == count, "\(odd)")
        }
    }

    @Test func readsThemWithTheQueue() throws {
        let entry = """
            {"id":"a","kind":"stuck","threadId":"t","projectId":"p","title":"T","since":0,"text":"Main fails",
             "links":[{"at":0,"length":4,"url":"https://example.com/a"}],"detail":"See #8",
             "detailLinks":[{"at":4,"length":2,"url":"https://example.com/b"}],
             "options":[],"multiSelect":false,"allowsText":true,"waiting":0,"source":{"type":"thread"},"until":9}
            """
        let answer = #"{"entries":[\#(entry)],"later":[\#(entry)],"held":[],"coordinators":{"total":0,"working":0}}"#
        let queue = try JSONDecoder().decode(Attention.self, from: Data(answer.utf8))
        for entry in [queue.entries.first, queue.later?.first?.entry] {
            #expect(entry?.links.links.map(\.length) == [4] && entry?.detailLinks.links.map(\.at) == [4])
        }
    }

    /// Also from within a button and what's read out as one, and without another line for it.
    @MainActor @Test func liesOverItsWordsWithoutMovingAny() async throws {
        let text = "Tell everyone 👩‍👩‍👧 who asked about the new fees, and then those who didn't"
        let links = CardLinks(links: [.init(at: 43, length: 12, url: Self.page)])
        #expect(links.places(in: text).map { String(text[$0.range]) } == ["new fees, an"])
        var spots: [LinkedLayout.Spot] = []
        var heights: [CGFloat] = []
        func row(_ links: CardLinks?) -> some View {
            Button {} label: { LinkedWords(text, links).bold().fixedSize(horizontal: false, vertical: true) }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { heights.append($0) }
        }
        let view = VStack {
            row(nil)
            row(links).overlayPreferenceValue(LinkedLayouts.self) { all in
                GeometryReader { proxy in
                    Color.clear.onChange(of: all.count, initial: true) { spots = LinkedLayout.spots(of: all, proxy) }
                }
            }
        }.frame(width: 220)
        let staged = try StagedWindow(size: CGSize(width: 300, height: 500))
        staged.window.rootViewController = UIHostingController(rootView: view)
        staged.window.isHidden = false
        #expect(await soon { !spots.isEmpty && heights.count == 2 })
        #expect(heights.first == heights.last)
        #expect(Set(spots.map(\.words)) == ["new fees, an"] && spots.count { $0.isFirst } == 1)
        #expect(spots.allSatisfy { $0.area.minX > -5 && $0.area.maxX < 225 && $0.area.maxY <= heights[0] + 1 })
    }
}
