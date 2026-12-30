import Foundation
import ImageIO
import SwiftUI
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

    /// They were made with the loops the code has.
    @Test(arguments: OrbState.allCases.filter { $0 != .over })
    func hasAllPictures(_ state: OrbState) throws {
        let file = try #require(Bundle.main.url(forResource: "orb-\(state)", withExtension: "heic"))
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

    @Test func takesOnTheNextSubjectsColour() {
        let (teal, pink) = (OrbTint(hue: 180), OrbTint(hue: 0))
        let reel = OrbReel()
        func shares(_ time: TimeInterval?, _ tint: OrbTint, _ state: OrbState = .working) -> [Double] {
            let layers = reel.layers(of: state, at: time, level: 0, tint: tint)
            return [OrbTint.icon, teal, pink].map { one in
                layers.filter { $0.tint == one }.map(\.share).reduce(0, +)
            }
        }
        func isNear(_ a: [Double], _ b: [Double]) -> Bool { zip(a, b).allSatisfy { abs($0 - $1) < 0.001 } }
        #expect(isNear(shares(10, .icon), [1, 0, 0]))
        #expect(isNear(shares(11, teal), [1, 0, 0]))
        #expect(isNear(shares(11.5, teal), [0.5, 0.5, 0]))
        // Another one on the way there goes on from what's to be seen.
        #expect(isNear(shares(11.5, pink), [0.5, 0.5, 0]))
        #expect(isNear(shares(12, pink), [0.25, 0.25, 0.5]))
        #expect(isNear(shares(12.5, pink), [0, 0, 1]))
        // Held still at once, and never where it's grey.
        #expect(isNear(shares(nil, teal), [0, 1, 0]))
        #expect(isNear(shares(nil, teal, .muted), [1, 0, 0]))
    }

    /// What the shader takes for a thread's colour, from the icon's blue.
    @Test(arguments: Array(stride(from: 0, to: 360, by: 15)))
    func hasTheThreadsColour(_ hue: Int) throws {
        func drawn(_ colour: Color) throws -> SIMD3<Float> {
            let renderer = ImageRenderer(content: colour.frame(width: 8, height: 8).tinted(OrbTint(hue: hue)))
            renderer.scale = 1
            let picture = try #require(renderer.cgImage)
            var bytes = [UInt8](repeating: 0, count: 4)
            let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
            CGContext(
                data: &bytes, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )?.draw(picture, in: CGRect(x: -4, y: -4, width: 8, height: 8))
            return SIMD3(Float(bytes[0]), Float(bytes[1]), Float(bytes[2]))
        }
        let blue = try drawn(Color(.sRGB, red: 0x2F / 255, green: 0xA3 / 255, blue: 0xEA / 255))
        let wanted = Oklab.screen(0.70, 0.13, Double(hue))
        func hueOf(_ c: SIMD3<Float>) -> Int {
            Oklab.hue(red: Double(c.x) / 255, green: Double(c.y) / 255, blue: Double(c.z) / 255)
        }
        let weights = SIMD3<Float>(0.213, 0.715, 0.072)
        func light(_ c: SIMD3<Float>) -> Float { (c * weights).sum() }
        let off = abs((hueOf(blue) - hue + 540) % 360 - 180)
        let lighter = abs(light(blue) - light(wanted))
        #expect(off <= 6 && lighter < 14, "\(blue) instead of \(wanted)")
        #expect(try drawn(.white).min() > 250)
    }
}
