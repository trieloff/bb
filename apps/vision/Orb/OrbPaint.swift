import CoreGraphics
import Foundation

/// Puts what a talk is about into ready-made frames, for where the shader can't run: the
/// watch, and CarPlay with the phone locked. It only adds and looks up, so any thread will do.
/// Each frame comes as a map from `orb maps`.
enum OrbPaint {
    /// What a map has, one below the other: how much of the colour above, of the one below and
    /// of white a pixel has, its alpha, how much it has of the picture, and from which place
    /// there, across and down.
    static let parts = 7

    static func frame(_ map: CGImage, about subject: OrbSubject) -> CGImage? {
        let side = map.width
        let count = side * side
        guard map.height == side * parts, let map = grey(map) else { return nil }
        let n = OrbSubject.side
        let seen = subject.picture.flatMap { pixels($0, n) }
        let (above, below) = (subject.above, subject.below)
        // Without a picture its place goes to the colour that's there.
        let middle = (above + below) / 2 * 255 * 0.9
        var out = [UInt8](repeating: 0, count: side * side * 4)
        for i in 0..<count where map[count * 3 + i] > 0 {
            var colour = above * Float(map[i]) + below * Float(map[count + i]) + Float(map[count * 2 + i])
            let share = Float(map[count * 4 + i]) / 255
            if share > 0 {
                if let seen {
                    let x = min(Float(n) - 1.001, max(0, Float(map[count * 5 + i]) / 255 * Float(n) - 0.5))
                    let y = min(Float(n) - 1.001, max(0, Float(map[count * 6 + i]) / 255 * Float(n) - 0.5))
                    let (left, top) = (Int(x), Int(y))
                    let (across, down) = (x - Float(left), y - Float(top))
                    func at(_ x: Int, _ y: Int) -> SIMD3<Float> {
                        let k = (y * n + x) * 4
                        return SIMD3(Float(seen[k]), Float(seen[k + 1]), Float(seen[k + 2]))
                    }
                    let upper = at(left, top) * (1 - across) + at(left + 1, top) * across
                    let lower = at(left, top + 1) * (1 - across) + at(left + 1, top + 1) * across
                    colour += (upper * (1 - down) + lower * down) * share
                } else {
                    colour += middle * share
                }
            }
            let most = Float(map[count * 3 + i])
            for part in 0..<3 { out[i * 4 + part] = UInt8(min(most, max(0, colour[part].rounded()))) }
            out[i * 4 + 3] = map[count * 3 + i]
        }
        return image(out, side: side)
    }

    static func image(_ pixels: [UInt8], side: Int) -> CGImage? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB), let data = CGDataProvider(data: Data(pixels) as CFData)
        else { return nil }
        return CGImage(
            width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: side * 4, space: space,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue), provider: data, decode: nil,
            shouldInterpolate: true, intent: .defaultIntent)
    }

    private static func pixels(_ picture: CGImage, _ side: Int) -> [UInt8]? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        guard
            let context = CGContext(
                data: &pixels, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        context.draw(picture, in: CGRect(x: 0, y: 0, width: side, height: side))
        return pixels
    }

    private static func grey(_ picture: CGImage) -> [UInt8]? {
        var pixels = [UInt8](repeating: 0, count: picture.width * picture.height)
        // Its own colours, or each value would be another.
        guard let space = picture.colorSpace, space.model == .monochrome,
            let context = CGContext(
                data: &pixels, width: picture.width, height: picture.height, bitsPerComponent: 8,
                bytesPerRow: picture.width, space: space, bitmapInfo: CGImageAlphaInfo.none.rawValue)
        else { return nil }
        context.draw(picture, in: CGRect(x: 0, y: 0, width: picture.width, height: picture.height))
        return pixels
    }
}
