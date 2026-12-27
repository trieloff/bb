import Foundation
import Testing

@testable import BBVisionWatch

@MainActor
struct DialTests {
    private func paces(asking: Int = 0, working: Int = 0, resting: Int = 0) -> [Pace] {
        let states: [Pace.State] =
            Array(repeating: .resting, count: resting) + Array(repeating: .working, count: working)
            + Array(repeating: .waiting(.question), count: asking)
        return states.enumerated().map { Pace(id: "thr_\($0)", hours: [], state: $1) }
    }

    @Test func givesEachItsMark() {
        let marks = Dial.marks(of: paces(asking: 2, working: 3, resting: 4), around: 400)
        #expect(marks.map(\.state) == [.asks, .asks, .works, .works, .works] + .init(repeating: .rests, count: 4))
        #expect(zip(marks, marks.dropFirst()).allSatisfy { $0.to < $1.from })
        #expect(marks.last.map { $0.to < 2 * .pi } == true)
    }

    /// Where there's no room for each, one still sees how many.
    @Test func joinsThoseAlikeOnASmallOne() throws {
        let marks = Dial.marks(of: paces(asking: 1, working: 11, resting: 33), around: 120)
        #expect(marks.map(\.state) == [.asks, .works, .rests])
        #expect(marks.allSatisfy { $0.to > $0.from })
        let rests = try #require(marks.last)
        #expect((rests.to - rests.from) / (2 * .pi) > 0.6)
    }

    @Test func isWholeWithNobodyOrAllAlike() {
        for paces in [[], paces(working: 1), paces(working: 60)] {
            #expect(Dial.marks(of: paces, around: 120).map { $0.to - $0.from } == [2 * .pi])
        }
    }
}
