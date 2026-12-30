import CoreGraphics
import Foundation

/// What a talk is about, as the orb's metal mirrors it: two colours, and mostly a picture.
struct OrbSubject: Equatable, @unchecked Sendable {
    /// Red, green and blue from 0 to 1, for what's above the drop and below it.
    var above: SIMD3<Float>
    var below: SIMD3<Float>
    /// `side` pixels square, made by `surroundings`.
    var picture: CGImage?

    static let side = 40

    /// As the shader takes them.
    var top: SIMD4<Float> { SIMD4(above, 1) }
    var bottom: SIMD4<Float> { SIMD4(below, picture == nil ? 0 : 1) }

    /// What hangs around the drop: the first picture large, up to two more beside it as in the
    /// thread's header. It's made even in brightness, so that a white page doesn't take the
    /// metal's light away and a black one doesn't put it out, and takes a little of `tint`.
    static func surroundings(_ pictures: [CGImage], tint: SIMD3<Float>) -> CGImage? {
        guard !pictures.isEmpty, let small = context(side, side) else { return nil }
        // So small that no word is left of a page, only that it is one.
        let all = Double(side)
        let places: [CGRect] =
            switch pictures.count {
            case 1: [CGRect(x: 0, y: 0, width: all, height: all)]
            case 2: [CGRect(x: 0, y: 0, width: all * 0.6, height: all), CGRect(x: all * 0.6, y: 0, width: all * 0.4, height: all)]
            default:
                [
                    CGRect(x: 0, y: 0, width: all * 0.6, height: all),
                    CGRect(x: all * 0.6, y: all / 2, width: all * 0.4, height: all / 2),
                    CGRect(x: all * 0.6, y: 0, width: all * 0.4, height: all / 2),
                ]
            }
        for (picture, place) in zip(pictures, places) {
            let factor = max(place.width / Double(picture.width), place.height / Double(picture.height))
            let (width, height) = (Double(picture.width) * factor, Double(picture.height) * factor)
            small.saveGState()
            small.clip(to: place)
            // Of a tall one rather its upper part, as in the header.
            small.draw(
                picture,
                in: CGRect(
                    x: place.midX - width / 2, y: place.minY - (height - place.height) * 0.58, width: width,
                    height: height))
            small.restoreGState()
        }
        even(small, tint: tint)
        return small.makeImage()
    }

    /// What it was about and what it's about now side by side, in one picture for the shader.
    static func pair(_ before: OrbSubject?, _ now: OrbSubject?) -> CGImage? {
        guard before?.picture != nil || now?.picture != nil, let both = context(side * 2, side) else { return nil }
        for (index, subject) in [before, now].enumerated() {
            guard let picture = subject?.picture else { continue }
            both.draw(picture, in: CGRect(x: index * side, y: 0, width: side, height: side))
        }
        return both.makeImage()
    }

    /// For where nothing has a picture.
    static var blank: CGImage? { context(2, 1)?.makeImage() }

    private static func context(_ width: Int, _ height: Int) -> CGContext? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        context?.interpolationQuality = .high
        return context
    }

    private static func even(_ context: CGContext, tint: SIMD3<Float>) {
        guard let data = context.data else { return }
        let count = context.width * context.height
        let bytes = data.bindMemory(to: UInt8.self, capacity: count * 4)
        let weights = SIMD3<Float>(0.299, 0.587, 0.114)
        func light(_ c: SIMD3<Float>) -> Float { (c * weights).sum() }
        var colours = (0..<count).map { i in
            SIMD3<Float>(Float(bytes[i * 4]), Float(bytes[i * 4 + 1]), Float(bytes[i * 4 + 2])) / 255
        }
        // Between its darkest and lightest twentieth it gets all of the light there is.
        let sorted = colours.map(light).sorted()
        let (low, high) = (sorted[count / 20], sorted[count - 1 - count / 20])
        let mean = sorted.reduce(0, +) / Float(count)
        let range = max(high - low, 0.25)
        let tone = max(light(tint), 0.05)
        for i in 0..<count {
            let c = colours[i]
            let old = light(c)
            var new = (old - mean) / range * 0.85 + 0.62
            new = min(1, max(0.06, new))
            // Its own colour, stronger, and what's grey in the thread's.
            var colour = c + (new - old)
            let strength = max(c.max() - c.min(), 0)
            colour = SIMD3(repeating: new) + (colour - SIMD3(repeating: new)) * 1.35
            let share = 0.62 * max(0, 1 - strength * 2.6)
            let tinted = tint / tone * new
            colour += (tinted - colour) * share
            colours[i] = colour.clamped(lowerBound: .zero, upperBound: .one)
        }
        soften(&colours, width: context.width)
        for i in 0..<count {
            for part in 0..<3 { bytes[i * 4 + part] = UInt8((colours[i][part] * 255).rounded()) }
            bytes[i * 4 + 3] = 255
        }
    }

    /// Each place with some of those beside it, across and then down. Metal has no pixels.
    private static func soften(_ colours: inout [SIMD3<Float>], width: Int) {
        let height = colours.count / width
        for (step, along, lines) in [(1, width, height), (width, height, width)] {
            let before = colours
            for line in 0..<lines {
                let start = line * (step == 1 ? width : 1)
                for place in 0..<along {
                    let (left, right) = (max(0, place - 1), min(along - 1, place + 1))
                    colours[start + place * step] =
                        before[start + place * step] * 0.5
                        + (before[start + left * step] + before[start + right * step]) * 0.25
                }
            }
        }
    }
}
