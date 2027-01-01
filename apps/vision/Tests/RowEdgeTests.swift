import SwiftUI
import Testing
import UIKit

@testable import BBVision

@MainActor
struct RowEdgeTests {
    @Observable
    final class Words { var text = "One line" }

    private struct Rows: View {
        let words: Words

        var body: some View {
            List { Text(words.text).rowEdge(SkyColours(hue: 52)) }
        }
    }

    /// At the largest size at which they stand in the margin.
    @Test("The numbers of a list are clear of the line") func leavesRoomForNumbers() {
        let traits = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(.xLarge))
        let size = UIFont.preferredFont(forTextStyle: .footnote, compatibleWith: traits).pointSize
        let font = UIFont.monospacedDigitSystemFont(ofSize: size, weight: .regular)
        let number = ("8." as NSString).size(withAttributes: [.font: font]).width
        let start = ThreadColumn.margin - ThreadColumn.markGap - number
        #expect(start >= ThreadEdge.inRows, "\(start)")
    }

    /// In a Mac's sidebar it was 8 points before the words, with the dot on it.
    @Test("On a Mac the line leaves the dot its room") func leavesRoomForTheDot() {
        let words = CGRect(x: 18, y: 9, width: 234, height: 36)
        let sidebar = ThreadEdge.span(
            of: CGRect(x: 10, y: 0, width: 250, height: 54), words: words,
            in: CGRect(x: 0, y: -100, width: 270, height: 600))
        #expect(sidebar == CGRect(x: 0, y: 0, width: 270, height: 54))
        // The dot is at most 12 wide, with its middle 7 before the words.
        #expect(sidebar.minX + ThreadEdge.inRows <= words.minX - 7 - 6)
        let wide = CGRect(x: -200, y: 0, width: 800, height: 54)
        #expect(ThreadEdge.span(of: wide, words: words, in: wide).minX == -2)
        // On a card it stays at the card's edge.
        let card = CGRect(x: 2, y: 0, width: 266, height: 54)
        #expect(ThreadEdge.span(of: card, words: words, in: wide).minX == 2)
    }

    /// A row gets its height only after its words, so the line would end too soon.
    @Test("The line is as high as its row, also once that grows") func reachesTheEnd() async throws {
        let scene = try #require(UIApplication.shared.connectedScenes.lazy.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        let words = Words()
        window.rootViewController = UIHostingController(rootView: Rows(words: words))
        window.isHidden = false
        defer { window.isHidden = true }
        func views(_ view: UIView) -> [UIView] { [view] + view.subviews.flatMap(views) }
        /// The line and its row, in the window.
        func places() -> (line: CGRect, row: CGRect)? {
            guard
                let cell = views(window).first(where: { $0 is UICollectionViewCell }),
                let line = views(cell).lazy.compactMap({ view in
                    view.layer.sublayers?.last { $0.delegate == nil && $0.bounds.width == ThreadEdge.inRows }
                }).first
            else { return nil }
            return (line.convert(line.bounds, to: window.layer), cell.convert(cell.bounds, to: window))
        }
        func fits() -> Bool {
            places().map { abs($0.line.height - $0.row.height) < 1 && abs($0.line.minX - $0.row.minX) < 1 } ?? false
        }
        #expect(await soon(fits), "\(String(describing: places()))")
        let before = try #require(places()?.row.height)
        words.text = "One line\nand another\nand one more"
        #expect(
            await soon { (places()?.row.height ?? 0) > before + 20 && fits() }, "\(String(describing: places()))")
    }
}
