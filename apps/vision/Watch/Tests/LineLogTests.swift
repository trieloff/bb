import Foundation
import Testing

@testable import BBVisionWatch

struct LineLogTests {
    private let began = Date(timeIntervalSince1970: 1_790_000_000)

    @Test func countsWhatBrokeAndForHowLong() {
        var log = LineLog(way: .sound, began: began)
        log.isConnected(true, at: began + 1)
        log.isLowered(true, at: began + 60)
        log.isLowered(true, at: began + 61)
        log.isConnected(false, "NSURLErrorDomain -1005", at: began + 90)
        log.isConnected(false, "again", at: began + 91)
        log.isConnected(true, at: began + 92.5)
        log.isLowered(false, at: began + 180)
        log.answered(after: 0.08)
        log.answered(after: 0.42)
        log.end("hung up", at: began + 303)
        #expect(
            log.summary == [
                "Sound, 5:03", "Broke once, 2.5 s", "Wrist down once, 2:00", "Slowest answer 0.4 s",
            ])
        #expect(log.text.contains("1:30 Broke: NSURLErrorDomain -1005"))
        #expect(log.text.hasSuffix("5:03 Over: hung up"))
    }

    @Test func countsWhatNeverCameBack() {
        var log = LineLog(way: .call, began: began)
        log.isLowered(true, at: began + 10)
        log.isConnected(false, at: began + 20)
        log.end("it didn’t come back", at: began + 50)
        #expect(log.summary[1] == "Broke once, 30.0 s")
        #expect(log.summary[2] == "Wrist down once, 0:40")
    }

    @Test func saysSoWhenItHeld() {
        var log = LineLog(way: .call, began: began)
        log.isConnected(true, at: began + 1)
        log.end("hung up", at: began + 300)
        #expect(log.summary[1...2] == ["Never broke", "Wrist never down"])
    }
}
