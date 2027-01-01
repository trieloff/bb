import Foundation

/// The colour at a place, in pixels from the top left. It may be asked between two of them.
typealias Paint = @Sendable (_ x: Float, _ y: Float) -> SIMD3<Float>

/// How the patterns become a picture, alone or together.
extension TextureArt {
    /// Draws every pixel once, and those at an edge as often as it takes for that to be smooth.
    func painted(_ paint: Paint) -> Pixels {
        let (width, height) = (width, height)
        let once = [SIMD3<Float>](unsafeUninitializedCapacity: width * height) { colours, count in
            for y in 0..<height {
                for x in 0..<width { colours[y * width + x] = paint(Float(x) + 0.5, Float(y) + 0.5) }
            }
            count = width * height
        }
        // Each of these is in a column and a row of its own.
        let places: [SIMD2<Float>] = [[0.375, 0.125], [0.875, 0.375], [0.125, 0.625], [0.625, 0.875]]
        return Pixels(width: width, height: height) { x, y in
            let index = y * width + x
            let colour = once[index]
            func isUnlike(_ other: Int) -> Bool {
                let apart = colour - once[other]
                return (apart * apart).sum() > 150
            }
            guard
                x > 0 && isUnlike(index - 1) || x < width - 1 && isUnlike(index + 1)
                    || y > 0 && isUnlike(index - width) || y < height - 1 && isUnlike(index + width)
            else { return colour }
            return places.reduce(.zero) { $0 + paint(Float(x) + $1.x, Float(y) + $1.y) } / Float(places.count)
        }
    }

    /// Each part is as large as its share and lies along the outline, the largest deepest in it.
    func mixture() -> Pixels {
        let hill = hill
        let (width, height) = (Float(width), Float(height))
        @Sendable func slope(_ x: Float, _ y: Float) -> Float { hill.slope(Int(x), y) }
        // Spread evenly over all of it, however wide it is.
        let count = 2000
        let slopes = (0..<count).map { index in
            let across = Float(index) * 0.618_034
            return slope((across - across.rounded(.down)) * (width - 1), (Float(index) + 0.5) / Float(count) * height)
        }
        .sorted(by: >)
        let whole = parts.map(\.tenths).reduce(0, +)
        var taken = 0
        let ends = parts.dropLast().map { part in
            taken += part.tenths
            return slopes[min(count - 1, count * taken / whole)]
        }
        let paints = parts.indices.map(paint)
        // What lies in front casts a little shadow on what's behind it.
        let shadow: (strength: Float, reach: Float) = (isDark ? 0.45 : 0.20, 3.2 * Float(scale))
        return painted { x, y in
            let here = slope(x, y)
            guard let part = ends.firstIndex(where: { here >= $0 }) ?? (ends.isEmpty ? nil : ends.count)
            else { return paints[0](x, y) }
            let colour = paints[part](x, y)
            guard part > 0 else { return colour }
            let steep = SIMD2(slope(min(width - 1, x + 1), y) - here, slope(x, y + 1) - here)
            let far = (ends[part - 1] - here) / max(0.0001, (steep * steep).sum().squareRoot())
            return colour * (1 - shadow.strength * exp(-far / shadow.reach))
        }
    }

    /// Side by side the parts have to be told apart, so each has some of the tones for itself.
    private static let reaches: [[SIMD2<Float>]] = [
        [[0, 1]],
        [[0.42, 0.95], [0, 0.34]],
        [[0.58, 0.98], [0.26, 0.42], [0, 0.12]],
    ]

    /// One of its parts over all of it, in the tones it has beside the others.
    func part(_ index: Int) -> TextureArt {
        var art = self
        art.texture = parts[index].texture
        art.parts = []
        art.reach = Self.reaches[parts.count - 1][index]
        return art
    }

    private func paint(of index: Int) -> Paint {
        let art = part(index)
        if let texture = art.texture, !Texture.first.contains(texture) { return art.pattern() }
        let pixels = art.band(nil, bar: 0)
        let (right, bottom) = (pixels.width - 1, pixels.height - 1)
        return { x, y in pixels[min(right, max(0, Int(x))), min(bottom, max(0, Int(y)))] }
    }

    /// What a pattern leaves on the ground: how much deeper than its mean a place is, from about
    /// -0.3 to 0.3.
    func trace(of paint: @escaping Paint) -> (Int, Int) -> Float {
        func light(_ colour: SIMD3<Float>) -> Float { (colour * SIMD3(0.2126, 0.7152, 0.0722)).sum() }
        let some = (0..<600).map { index in
            let across = Float(index) * 0.618_034
            return light(
                paint((across - across.rounded(.down)) * Float(width), Float(index) / 600 * Float(height)))
        }
        let mean = some.reduce(0, +) / Float(some.count)
        let spread = (some.map { ($0 - mean) * ($0 - mean) }.reduce(0, +) / Float(some.count)).squareRoot()
        // Deep is dark in the light and light in the dark.
        let strength = (isDark ? 0.16 : -0.16) / max(1, spread)
        return { x, y in
            let (x, y) = (Float(x), Float(y))
            let two = paint(x + 0.25, y + 0.25) + paint(x + 0.75, y + 0.75)
            return min(0.3, max(-0.3, (light(two) / 2 - mean) * strength))
        }
    }
}
