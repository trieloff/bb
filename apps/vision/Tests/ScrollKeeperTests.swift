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

    /// It's drawn on its way there, but is there: a finger finds everything in its new place.
    @Test(.enabled(if: !UIAccessibility.isReduceMotionEnabled))
    func glidesOnlyForWhatWasSent() async throws {
        let staged = try StagedWindow(size: CGSize(width: 400, height: 600))
        let keeper = ScrollKeeper()
        var sent: UUID?
        keeper.sent = { sent }
        staged.window.rootViewController = UIHostingController(
            rootView: ScrollView {
                Color.clear.frame(height: 3000).background { ScrollKeeperPlace(keeper: keeper) }
            })
        staged.window.isHidden = false
        #expect(await soon { (Self.scroll(in: staged.window)?.contentSize.height ?? 0) >= 3000 })
        let scroll = try #require(Self.scroll(in: staged.window))

        /// Makes room below, and says whether it glides.
        func glides(for room: Double) -> Bool {
            scroll.layer.removeAllAnimations()
            scroll.contentInset.bottom = room
            let end = scroll.contentSize.height + scroll.adjustedContentInset.bottom - scroll.bounds.height
            #expect(abs(scroll.bounds.minY - end) < 2, "It isn't there at once")
            return scroll.layer.animationKeys()?.contains { $0.hasPrefix(ScrollKeeper.glideKey) } == true
        }
        // The first one learns how things stand.
        _ = glides(for: 40)
        try await Task.sleep(for: .milliseconds(200))
        #expect(!glides(for: 80), "The keyboard has its own way")
        sent = UUID()
        #expect(glides(for: 150))
        try await Task.sleep(for: .milliseconds(200))
        #expect(!glides(for: 200), "What comes later has nothing to do with it")
        sent = nil
        #expect(!glides(for: 250), "It has arrived")
    }

    @Test(arguments: [(0.5, false), (60.0, true), (-60.0, false), (300.0, false)])
    func glidesNotFar(way: Double, glides: Bool) {
        #expect(ScrollKeeper.glides(by: way) == glides)
    }

    private static func scroll(in view: UIView) -> UIScrollView? {
        view as? UIScrollView ?? view.subviews.lazy.compactMap(scroll).first
    }
}
