import CoreGraphics
import Foundation
import Testing

@testable import BBVision

@Suite("A thread's drawing, cut out of paper")
struct SheetsTests {
    private static let mixture = [
        ThreadDrawing.Part(texture: .ribs, tenths: 6), .init(texture: .grain, tenths: 3), .init(texture: .print, tenths: 1),
    ]

    private func art(
        _ place: TextureArt.Place, _ parts: [ThreadDrawing.Part] = [], texture: Texture? = .ribs
    ) -> TextureArt {
        var art = TextureArt(
            texture: texture, place: place, hue: 150, isDark: true, size: CGSize(width: 80, height: 60), scale: 1)
        art.parts = parts
        return art
    }

    @Test("Each part has its share of the sheets, and a large one a step in it") func isCutByShares() {
        let one = Sheets.cuts([])
        #expect(one.map(\.end) == [0.25, 0.5, 0.75, 1])
        #expect(Set(one.map(\.part)) == [0])

        let cuts = Sheets.cuts(Self.mixture)
        #expect(cuts.map(\.part) == [0, 0, 1, 2])
        #expect(zip(cuts.map(\.end), [0.3, 0.6, 0.9, 1]).allSatisfy { abs($0 - $1) < 0.001 })
        #expect(cuts.count <= Sheets.most)
    }

    @Test("None covers more than the one behind it, and the last one covers all", arguments: [[], mixture])
    func lieOneBehindTheOther(_ parts: [ThreadDrawing.Part]) throws {
        for place in [TextureArt.Place.open, .band(bar: 20), .sky(bar: 20), .tile] {
            let sheets = try #require(Sheets(art(place, parts)), "\(place)")
            let covered = try sheets.images.map(covered)
            #expect(covered.first == 1, "\(place) has a hole: \(covered)")
            // Over water it's level at the top, where a small part at the back is hidden.
            #expect(zip(covered, covered.dropFirst()).allSatisfy { $0 >= $1 }, "\(place): \(covered)")
            #expect((covered.last ?? 0) > 0.05, "\(place) has an empty sheet: \(covered)")
        }
    }

    @Test("What goes over into something else stays flat") func leavesTheRest() {
        for place in [TextureArt.Place.ground, .foot, .top] { #expect(Sheets(art(place)) == nil, "\(place)") }
        #expect(Sheets(art(.open, texture: nil)) == nil, "One without a texture is cut")
    }

    /// How much of it isn't clear.
    private func covered(_ image: CGImage) throws -> Double {
        var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
        try bytes.withUnsafeMutableBytes { bytes in
            let context = try #require(
                CGContext(
                    data: bytes.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8,
                    bytesPerRow: image.width * 4, space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        }
        let alphas = stride(from: 3, to: bytes.count, by: 4).map { bytes[$0] }
        return Double(alphas.count { $0 > 127 }) / Double(alphas.count)
    }
}
