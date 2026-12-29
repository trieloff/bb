import SwiftUI
import Testing
import UIKit

@testable import BBVision

@MainActor
struct GalleryStripTests {
    @Observable
    final class Cards {
        struct Card: Identifiable { let id: Int; let width: Double }
        var all: [Card] = []
        var column = ThreadColumn(in: 402)

        /// In no order, as those of an agent.
        func add(_ count: Int) {
            all += (all.count..<all.count + count).map {
                Card(id: $0, width: [312, 218.4, 312, 123.75, 391.1][($0 * $0 + $0 / 3) % 5])
            }
        }
    }

    private struct Strip: View {
        let cards: Cards

        var body: some View {
            GalleryStrip(items: cards.all, isLive: true) { min($0.width, cards.column.width) } card: { card in
                Color.gray.frame(width: min(card.width, cards.column.width), height: 100)
            }
                .frame(width: cards.column.width, height: 100)
                .padding(.leading, cards.column.lead)
                .padding(.trailing, cards.column.trail)
                .environment(\.threadColumn, cards.column)
        }
    }

    private func scroll(in window: UIWindow) -> UIScrollView? {
        var views: [UIView] = [window]
        while let view = views.popLast() {
            if let scroll = view as? UIScrollView { return scroll }
            views += view.subviews
        }
        return nil
    }

    /// SwiftUI went to and fro between two places here, for ever: as the room grew with
    /// a lot of new cards, and one more came.
    @Test func comesToRest() async throws {
        let staged = try StagedWindow(size: CGSize(width: 466, height: 300))
        for first in 1...40 {
            let cards = Cards()
            cards.column = ThreadColumn(in: 466)
            cards.add(first)
            staged.window.frame.size.width = 466
            staged.window.rootViewController = UIHostingController(rootView: Strip(cards: cards))
            staged.window.isHidden = false
            try await Task.sleep(for: .milliseconds(120))
            cards.add(60)
            CATransaction.flush()
            try await Task.sleep(for: .milliseconds(first % 3 * 17))
            staged.window.frame.size.width = 820
            cards.column = ThreadColumn(in: 820)
            if first % 2 == 0 { CATransaction.flush() }
            cards.add(1)
            CATransaction.flush()
            try await Task.sleep(for: .milliseconds(17))
        }
    }

    /// Its last card ends where the text does, whatever came and however wide it is.
    @Test func staysAtItsEnd() async throws {
        let staged = try StagedWindow(size: CGSize(width: 402, height: 300))
        let cards = Cards()
        cards.add(2)
        staged.window.rootViewController = UIHostingController(rootView: Strip(cards: cards))
        staged.window.isHidden = false
        for (added, room) in [(0, 402.0), (1, 402), (40, 402), (150, 402), (0, 951), (3, 466)] {
            cards.add(added)
            staged.window.frame.size.width = room
            cards.column = ThreadColumn(in: room)
            var left = Double.nan
            // It may be there from before, and is about to leave.
            try await Task.sleep(for: .milliseconds(100))
            let isThere = await soon {
                guard let scroll = scroll(in: staged.window) else { return false }
                left = scroll.contentSize.width + scroll.adjustedContentInset.right - scroll.bounds.maxX
                return abs(left) < 2
            }
            #expect(isThere, "\(left) left with \(cards.all.count) in \(room)")
        }
    }
}
