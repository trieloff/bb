import SwiftUI
import Testing
import UIKit

@testable import BBVision

@MainActor
struct ScrollKeeperTests {
    /// The header may only learn how much it needs once something is held.
    @Test func holdsBelowTheHeader() async throws {
        let staged = try StagedWindow(size: CGSize(width: 400, height: 600))
        let keeper = ScrollKeeper()
        staged.window.rootViewController = UIHostingController(
            rootView: ScrollView {
                Color.clear.frame(height: 3000).background { ScrollKeeperPlace(keeper: keeper) }
            })
        staged.window.isHidden = false
        #expect(await soon { (Self.scroll(in: staged.window)?.contentSize.height ?? 0) >= 3000 })
        let scroll = try #require(Self.scroll(in: staged.window))

        let aim = Conversation.Aim(id: "new", isMessage: false, turn: 1)
        keeper.takeAim = { aim }
        keeper.place(aim, at: 1000)
        /// How far below the bar it stands.
        var depth: Double { 1000 - scroll.bounds.minY - scroll.adjustedContentInset.top }
        let bare = depth
        #expect(bare < 40)
        for height in [36.0, 92, 0] {
            keeper.note(header: height)
            #expect(depth == bare + height)
        }
    }

    private static func scroll(in view: UIView) -> UIScrollView? {
        view as? UIScrollView ?? view.subviews.lazy.compactMap(scroll).first
    }
}
