import CoreGraphics
import Foundation

/// A thread's drawing taken apart into the sheets of paper it could be cut from, the one at the
/// back first. Together, one right on the other, they look much like the drawing.
struct Sheets: Sendable {
    let images: [CGImage]

    /// What they take of the memory.
    var cost: Int { images.reduce(0) { $0 + $1.bytesPerRow * $1.height } }

    /// How many there are at most.
    static let most = 4
    /// How high they stand in a thumbnail, all together and with something to spare.
    static func height(_ side: Double) -> Double { side / 11 * Double(most) }
    /// Further back there's less light.
    private static let darker: Float = 0.10
    private static let shadow: Float = 0.5
    private static let edge: Float = 0.10

    @concurrent
    static func cut(_ art: TextureArt) async -> Sheets? { Sheets(art) }

    /// Nil for what isn't a drawing.
    init?(_ art: TextureArt) {
        let (width, height) = (art.width, art.height)
        guard art.hasSheets, width > 1, height > 1 else { return nil }
        let hill = art.hill
        let slopes = [Float](unsafeUninitializedCapacity: width * height) { slopes, count in
            for y in 0..<height { for x in 0..<width { slopes[y * width + x] = hill.slope(x, Float(y)) } }
            count = width * height
        }
        let cuts = Self.cuts(art.parts)
        // Where each sheet ends, for it to have its share of all of it.
        let some = stride(from: 0, to: slopes.count, by: max(1, slopes.count / 3000)).map { slopes[$0] }
            .sorted(by: >)
        let ends = cuts.map { some[min(some.count - 1, Int(Double(some.count) * $0.end))] }
        let paints = art.parts.isEmpty ? [art.band(nil, bar: 0)] : art.parts.indices.map { art.part($0).band(nil, bar: 0) }
        let scale = Float(art.scale)
        let (reach, rim) = ((art.place == .tile ? 2.6 : 7) * scale, 1.6 * scale)
        images = cuts.indices.reversed().compactMap { index in
            let paint = paints[cuts[index].part]
            let isLast = index == cuts.count - 1
            return Pixels(width: width, height: height, hasAlpha: true) { x, y in
                let here = slopes[y * width + x]
                let across = slopes[y * width + min(width - 1, x + 1)] - here
                let down = slopes[min(height - 1, y + 1) * width + x] - here
                let steep = max(0.0002, (across * across + down * down).squareRoot())
                /// How far within the sheet, in pixels.
                let within = isLast ? .infinity : (here - ends[index]) / steep
                guard within > -0.5 else { return .zero }
                var colour = paint[x, y] * (1 - Self.darker * Float(index))
                if index > 0 {
                    // What lies in front throws its shadow on it.
                    let far = max(0, ends[index - 1] - here) / steep
                    colour *= 1 - Self.shadow * exp(-far / reach)
                }
                // Where it was cut it's light.
                if within < rim { colour += 255 * Self.edge * (1 - max(0, within) / rim) }
                return SIMD4(colour, min(1, within + 0.5))
            }.image
        }
        guard images.count == cuts.count else { return nil }
    }

    /// Up to where each sheet goes, as a share of all, and which part it's made of. The one in
    /// front comes first.
    static func cuts(_ parts: [ThreadDrawing.Part]) -> [(end: Double, part: Int)] {
        let shares = parts.isEmpty ? [1] : parts.map { Double($0.tenths) }
        let whole = shares.reduce(0, +)
        var taken = 0.0
        return shares.enumerated().flatMap { part, share in
            let (share, from) = (share / whole, taken)
            taken += share
            // A large part has a step in it, too.
            let steps = shares.count == 1 ? most : share > 0.45 ? 2 : 1
            return (1...steps).map { (from + share * Double($0) / Double(steps), part) }
        }
    }
}

extension TextureArt {
    /// Whether it's a drawing to cut out of paper.
    var hasSheets: Bool { texture != nil && isWhole }

    /// Whether it has nothing around it that it goes over into.
    var isWhole: Bool {
        switch place {
        case .band, .sky, .open, .tile: true
        case .ground, .foot, .top: false
        }
    }
}
