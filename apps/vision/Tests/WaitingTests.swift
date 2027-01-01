import Testing

struct WaitingTests {
    @Test func countsOnlyWhatItGotToLook() {
        let start = ContinuousClock.now
        var time = WaitingTime(from: start)
        time.look(at: start + .milliseconds(20))
        #expect(time.passed == .milliseconds(20))
        // Nobody had a turn for a minute.
        time.look(at: start + .seconds(60))
        #expect(time.passed == .milliseconds(270))
        time.look(at: start + .seconds(60) + .milliseconds(30))
        #expect(time.passed == .milliseconds(300))
    }
}
