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

    // MARK: - The way to the end

    @MainActor
    @Observable
    final class Content { var height = 9000.0 }

    private struct Growing: View {
        let content: Content
        let keeper: ScrollKeeper

        var body: some View {
            ScrollView {
                Color.clear.frame(height: content.height).background { ScrollKeeperPlace(keeper: keeper) }
            }
        }
    }

    /// In a long thread guesses turn into heights all the way there, and an answer may come in.
    /// It began anew with each, and took two seconds.
    @Test(.enabled(if: !UIAccessibility.isReduceMotionEnabled && UIView.areAnimationsEnabled))
    func goesToTheEndOnceWhileThatMovesOn() async throws {
        let staged = try StagedWindow(size: CGSize(width: 400, height: 600))
        let keeper = ScrollKeeper()
        let content = Content()
        staged.window.rootViewController = UIHostingController(rootView: Growing(content: content, keeper: keeper))
        staged.window.isHidden = false
        #expect(await soon { (Self.scroll(in: staged.window)?.contentSize.height ?? 0) >= 9000 })
        let scroll = try #require(Self.scroll(in: staged.window))
        var left: Double {
            scroll.contentSize.height + scroll.adjustedContentInset.bottom - scroll.bounds.maxY
        }
        scroll.contentOffset.y = 3000
        await frames(2)

        keeper.goToEnd()
        #expect(left <= 600 * ScrollKeeper.run + 1, "It rushes past what nobody can see")
        // Each step as it's made: on a busy Mac all of them fit between two looks at it.
        var seen = [scroll.contentOffset.y]
        let steps = scroll.layer.observe(\.bounds) { _, _ in
            MainActor.assumeIsolated {
                seen.append(scroll.contentOffset.y)
                if seen.count < 400 { content.height += 30 }
            }
        }
        #expect(await soon { !keeper.isRunning })
        steps.invalidate()
        #expect(keeper.runs == 1)
        #expect(seen.count > 3 && zip(seen, seen.dropFirst()).allSatisfy { $1 >= $0 }, "It goes back: \(seen)")
        await frames(3)
        #expect(abs(left) < 1, "It's \(left) short of the end")
        #expect(scroll.contentSize.height > 9000)
    }

    @Test func takesItsTimeWhereverItBegins() {
        for length in [50.0, 800] {
            var run = ScrollKeeper.Run(length: length)
            var steps = [run.left]
            while !run.isOver, steps.count < 100 {
                run.go(on: 1.0 / 60)
                steps.append(run.left)
            }
            #expect(steps.first == length && steps.last == 0 && (18...19).contains(steps.count - 1))
            #expect(zip(steps, steps.dropFirst()).allSatisfy { $1 < $0 })
        }
        // A frame that took long doesn't have it leap.
        var run = ScrollKeeper.Run(length: 800)
        run.go(on: 2)
        #expect(run.left > 500)
    }

    private static func scroll(in view: UIView) -> UIScrollView? {
        view as? UIScrollView ?? view.subviews.lazy.compactMap(scroll).first
    }
}
