import SwiftUI
import Testing
import UIKit

@testable import BBVision

@MainActor
struct RowGroundTests {
    @Observable
    final class Words { var text = "One line" }

    private struct Rows: View {
        static let shade = Shade(Color(hex: 0x336699))
        let words: Words

        var body: some View {
            List { Text(words.text).rowGround(Self.shade) }
        }
    }

    /// A row gets its height only after its words, so the ground would end too soon.
    @Test("The ground is as large as its row, also once that grows") func reachesTheEnd() async throws {
        let scene = try #require(UIApplication.shared.connectedScenes.lazy.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        let words = Words()
        window.rootViewController = UIHostingController(rootView: Rows(words: words))
        window.isHidden = false
        defer { window.isHidden = true }
        func views(_ view: UIView) -> [UIView] { [view] + view.subviews.flatMap(views) }
        /// The ground and its row, in the window.
        func places() -> (ground: CGRect, row: CGRect)? {
            guard
                let cell = views(window).first(where: { $0 is UICollectionViewCell }),
                let ground = views(cell).lazy.compactMap({ view in
                    view.layer.sublayers?.last { $0.delegate == nil && $0.backgroundColor == UIColor(Rows.shade.light).cgColor }
                }).first
            else { return nil }
            return (ground.convert(ground.bounds, to: window.layer), cell.convert(cell.bounds, to: window))
        }
        func fits() -> Bool {
            places().map { abs($0.ground.height - $0.row.height) < 1 && abs($0.ground.width - $0.row.width) < 1 } ?? false
        }
        #expect(await soon(fits), "\(String(describing: places()))")
        let before = try #require(places()?.row.height)
        words.text = "One line\nand another\nand one more"
        #expect(
            await soon { (places()?.row.height ?? 0) > before + 20 && fits() }, "\(String(describing: places()))")
    }
}
