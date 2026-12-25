import Testing

@testable import BBVision

struct DeparturesTests {
    @Test func takesNoticeOfAPageOnlyOnceItIsWhereItWasSent() {
        let now = ContinuousClock.now
        var departures = Departures()
        departures.leave("/a", for: "/b", at: now)
        departures.leave("/b", for: "/c", at: now)
        #expect(departures.isLate("/a", at: now) && departures.isLate("/b", at: now))
        #expect(!departures.isLate("/c", at: now) && !departures.isLate("/d", at: now))
        // Sent back at once.
        departures.leave("/c", for: "/a", at: now)
        #expect(!departures.isLate("/a", at: now))
        // Long after, the page went there by itself.
        #expect(!departures.isLate("/b", at: now + .seconds(4)))
        departures.arrive()
        #expect(!departures.isLate("/b", at: now))
    }
}
