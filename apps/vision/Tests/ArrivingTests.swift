import SwiftUI
import Testing
import UIKit

@testable import BBVision

/// The next card in the Inbox comes in from the side, and only once.
@MainActor
struct ArrivingTests {
    private final class Seen { var frames: [CGRect] = [] }

    private func frames(of arrival: InboxFocus.Arrival?) async throws -> [CGRect] {
        let seen = Seen()
        let scene = try #require(UIApplication.shared.connectedScenes.lazy.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(
            rootView: Color.red.frame(width: 100, height: 50)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { seen.frames.append($0) }
                .modifier(Arrives(arrival)))
        window.isHidden = false
        window.layoutIfNeeded()
        for _ in 0..<200 where seen.frames.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
        try await Task.sleep(for: .milliseconds(500))
        window.isHidden = true
        return seen.frames
    }

    @Test func endsInItsPlace() async throws {
        let still = try #require(try await frames(of: nil).last)
        for side in [InboxFocus.Arrival.Side.before, .after, nil] {
            let frames = try await frames(of: .init(side: side))
            #expect(frames.last == still, "It stays beside its place")
        }
    }

    @Test func doesNotArriveAgain() async throws {
        let arrival = InboxFocus.Arrival(side: .after)
        #expect(arrival.isFresh)
        try await Task.sleep(for: .milliseconds(550))
        #expect(!arrival.isFresh)
    }
}
