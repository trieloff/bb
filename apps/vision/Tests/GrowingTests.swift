import CoreGraphics
import Testing

@testable import BBVision

/// Whether something large may shrink back into its small copy, or has to fade.
struct GrowingTests {
    private let screen = CGRect(x: 0, y: 0, width: 400, height: 800)

    @Test func goesBackToWhatShows() {
        #expect(Sight.shows(CGRect(x: 40, y: 300, width: 300, height: 180), in: [screen]))
    }

    @Test func fadesOnceItIsOutOfSight() {
        #expect(!Sight.shows(CGRect(x: 40, y: 900, width: 300, height: 180), in: [screen]))
        #expect(!Sight.shows(CGRect(x: 40, y: -170, width: 300, height: 180), in: [screen]))
    }

    @Test func takesHalfOfItForThere() {
        #expect(Sight.shows(CGRect(x: 40, y: 700, width: 300, height: 180), in: [screen]))
        #expect(!Sight.shows(CGRect(x: 40, y: 720, width: 300, height: 180), in: [screen]))
    }

    @Test func looksInTheStripAroundIt() {
        // The strip is in view, but the card was pushed out of it.
        let strip = CGRect(x: 320, y: 0, width: 400, height: 180)
        #expect(!Sight.shows(CGRect(x: 0, y: 0, width: 300, height: 180), in: [screen, strip]))
    }

    @Test func takesWhatFillsTheScreenForThere() {
        #expect(Sight.shows(CGRect(x: 0, y: -1000, width: 400, height: 3000), in: [screen]))
    }

    @Test func isThereWhereNothingScrolls() { #expect(Sight.shows(screen, in: [])) }
}
