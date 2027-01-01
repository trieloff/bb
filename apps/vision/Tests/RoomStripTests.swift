#if os(visionOS)
    import SwiftUI
    import Testing

    @testable import BBVision

    @Suite("A strip that goes on beside the window")
    @MainActor
    struct RoomStripTests {
        /// Five cards in a window of 1,000 points, which begin 100 points from its left edge.
        private func strip(scrolledBy distance: Double = 0, edges: Edge.Set = .horizontal) -> RoomStrip {
            let strip = RoomStrip()
            strip.cards = (0..<5).map { .init(id: $0, start: Double($0) * 310, width: 300) { AnyView(EmptyView()) } }
            strip.sight = .init(top: 200, height: 280, start: 0, window: 1000, opacity: 1, edges: edges)
            strip.offset = distance - 100
            return strip
        }

        @Test("There's only something beside the window while cards are there") func isOutWithCards() {
            #expect(strip().outside == .trailing)
            #expect(strip(scrolledBy: 300).outside == .horizontal)
            #expect(strip(scrolledBy: 640).outside == .leading)
            #expect(strip(scrolledBy: 300, edges: .trailing).outside == .trailing, "It goes where something else stands")
        }

        @Test("A card goes on outside where it ends in the window") func goesOn() {
            let strip = strip()
            // From 720 to 1020, and from 1030.
            #expect(strip.beyond(strip.cards[2], .trailing) == -280...20)
            #expect(strip.beyond(strip.cards[3], .trailing) == 30...330)
            strip.offset = 200
            #expect(strip.beyond(strip.cards[0], .leading) == -100...200)
        }

        @Test("A card is flat in the window's edge, and deep within the window") func flattens() {
            let strip = strip()
            #expect(strip.depth(of: 1) == 1)
            #expect(strip.depth(of: 2) == 0.5)
            strip.offset = 50
            #expect(strip.depth(of: 3) < 0.1)
        }

        @Test("Where a list or the details begin, a card has no box") func isFlatBelowAList() {
            let strip = strip(edges: .trailing)
            strip.clear = 100...1000
            #expect(strip.depth(of: 0) < 0.1, "It begins where the list ends")
            strip.offset = -120
            #expect(strip.depth(of: 0) == 1)
            strip.offset = -95
            #expect(strip.depth(of: 0) == 0)
            // Nothing stands beside it there.
            strip.sight.edges = .horizontal
            #expect(strip.depth(of: 0) > 0)
            strip.sight.edges = []
            strip.offset = -81
            #expect(strip.depth(of: 2) == 0 && strip.depth(of: 1) == 1)
        }

        private final class Token {}
        private struct Piece: Identifiable { let id: Int }

        @Test("It goes with its gallery, though it has the cards") func isGoneWithItsGallery() async throws {
            weak var kept: Token?
            var hasCards = false
            try await {
                let token = Token()
                kept = token
                let staged = try StagedWindow(size: CGSize(width: 600, height: 300))
                staged.window.rootViewController = UIHostingController(
                    rootView: GalleryStrip(items: (0..<3).map { Piece(id: $0) }) { _ in 200 } card: { [token] _ in
                        Color.clear.onAppear { withExtendedLifetime(token) { hasCards = true } }
                    })
                staged.window.isHidden = false
                #expect(await soon { hasCards })
                await frames(5)
            }()
            #expect(await soon(within: .seconds(10)) { kept == nil })
        }

        @Test("Let go, it comes to rest with a card where the first one begins") func comesToRest() {
            let cards = strip().cards
            #expect(RoomStrip.rest(near: 180, in: -100...640, of: cards) == 210)
            #expect(RoomStrip.rest(near: -900, in: -100...640, of: cards) == -100)
            #expect(RoomStrip.rest(near: 2000, in: -100...640, of: cards) == 640)
        }

        @Test("Two windows of the app don't reach into each other") func leavesRoom() {
            let (windows, main, thread) = (RoomNeighbours(), UUID(), UUID())
            windows.note(main, .main)
            #expect(windows.free(for: .main) == .trailing)
            windows.note(thread, .beside)
            #expect(windows.free(for: .main).isEmpty)
            #expect(windows.free(for: .beside) == .trailing)
            windows.note(main, nil)
            #expect(windows.free(for: .beside) == .horizontal)
        }
    }
#endif
