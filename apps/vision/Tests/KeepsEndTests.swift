import SwiftUI
import Testing
import UIKit

@testable import BBVision

/// A list scrolled to its end is where it was once the thread over it is gone.
@MainActor
struct KeepsEndTests {
    @MainActor
    @Observable
    final class Place {
        var isCovered = false
        /// What the bar at the top takes, and the tab bar with what's always below it.
        var top = 82.0
        var bar = 83.0
        /// Here the test says when, as a slow Mac may take longer for a few frames than the app waits.
        @ObservationIgnored var hasBarsBack = false
    }

    private struct Room: View {
        let place: Place

        var body: some View {
            List(0..<60, id: \.self) { Text("Row \($0)") }
                .modifier(
                    KeepsEnd(isCovered: place.isCovered) {
                        while !place.hasBarsBack { try await Task.sleep(for: .milliseconds(20)) }
                    })
                .safeAreaPadding(.top, place.top)
                .safeAreaPadding(.bottom, place.bar)
        }
    }

    @Test func staysWhileBarsAreAway() async throws {
        let staged = try StagedWindow(size: CGSize(width: 400, height: 600))
        let place = Place()
        staged.window.rootViewController = UIHostingController(rootView: Room(place: place))
        staged.window.isHidden = false
        var found: UIScrollView?
        #expect(await soon {
            found = Self.list(in: staged.window)
            return found.map { $0.contentSize.height > 1000 && $0.adjustedContentInset.bottom >= 83 } ?? false
        })
        let list = try #require(found)
        func end() -> Double {
            Double(list.contentSize.height + list.adjustedContentInset.bottom - list.bounds.height)
        }
        // Rows are measured on the way there.
        #expect(await soon {
            list.setContentOffset(CGPoint(x: 0, y: end()), animated: false)
            list.layoutIfNeeded()
            return abs(list.contentOffset.y - end()) < 0.5
        })
        let before = list.contentOffset.y

        place.isCovered = true
        await frames(3)
        place.bar = 34
        await frames(5)
        #expect(abs(list.contentOffset.y - before) < 0.5, "It moved as the tab bar went")
        place.isCovered = false
        // As on a closed iPhone Duo, for a moment.
        place.top = 24
        await frames(3)
        (place.top, place.bar) = (82, 83)
        await frames(5)
        #expect(abs(list.contentOffset.y - before) < 0.5, "It moved as it came back")

        // From then on it goes by what's there again.
        place.hasBarsBack = true
        #expect(await soon {
            place.bar = place.bar == 34 ? 35 : 34
            await frames(2)
            return list.adjustedContentInset.bottom < 60
        })
    }

    private static func list(in view: UIView) -> UIScrollView? {
        if let list = view as? UICollectionView { return list }
        return view.subviews.lazy.compactMap(list).first
    }
}
