import Foundation
import ImageIO
import Testing

@testable import BBVisionWatch

@MainActor
struct OrbReelTests {
    @Test func fadesFromOnePictureToTheNextAndRoundAgain() {
        var picker = OrbPicker(.listening)
        let first = picker.pick(at: 100.05, level: 0)
        #expect(first.from == .init(phase: 0, level: 0) && first.to == .init(phase: 1, level: 0))
        #expect(abs(first.share - 0.5) < 0.001)
        let last = picker.pick(at: 101.95, level: 0)
        #expect(last.from.phase == 19 && last.to.phase == 0)
    }

    @Test func takesTheNearestLevelWithTheNextPicture() {
        var picker = OrbPicker(.speaking)
        #expect(picker.pick(at: 10.01, level: 0.3).from.level == 1)
        // Louder in the middle of a fade: the two stay.
        #expect(picker.pick(at: 10.06, level: 1).to.level == 1)
        let louder = picker.pick(at: 10.11, level: 1)
        #expect(louder.from.level == 1 && louder.to.level == 3)
        let quiet = picker.pick(at: 10.21, level: 0)
        #expect(quiet.from.level == 3 && quiet.to.level == 2)
        // After a pause there's nothing to go on from.
        #expect(picker.pick(at: 20.01, level: 0).from.level == 0)
        #expect(picker.pick(at: 30.01, level: 7).from.level == 3)
    }

    @Test func hasOneLevelWhereNobodyIsHeard() {
        var picker = OrbPicker(.working)
        #expect(picker.pick(at: 10.01, level: 1).from.level == 0)
    }

    /// The numbers in the code are those the pictures were made with.
    @Test(arguments: OrbState.allCases)
    func hasAllPictures(_ state: OrbState) throws {
        let file = try #require(Bundle.main.url(forResource: "orb-\(state.rawValue)", withExtension: "heic"))
        let source = try #require(CGImageSourceCreateWithURL(file as CFURL, nil))
        #expect(CGImageSourceGetCount(source) == state.phases * state.levels)
        #expect(OrbReel().layers(of: state, at: nil, level: 0).count == 1)
    }

    @Test func becomesTheNextStateGently() {
        let reel = OrbReel()
        _ = reel.layers(of: .muted, at: 10, level: 0)
        let begun = reel.layers(of: .connecting, at: 10.01, level: 0)
        #expect(begun.first?.share == 1 && abs(begun.map(\.share).reduce(0, +) - 1) < 0.001)
        #expect(reel.layers(of: .connecting, at: 10.51, level: 0).count == 2)
        // Held still, it's there at once.
        #expect(reel.layers(of: .muted, at: nil, level: 0).map(\.share) == [1])
    }
}
