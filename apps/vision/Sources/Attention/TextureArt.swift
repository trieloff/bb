import Accelerate
import CoreGraphics
import Foundation

/// A picture of a thread's texture, drawn once at whole pixels. What scrolls moves over
/// it, so it's never drawn again for that.
struct TextureArt: Hashable, Sendable {
    enum Place: Hashable, Sendable {
        /// Behind a bar that reaches down to `bar`; 0 if nothing lies on it.
        case band(bar: Double)
        /// The same over a coordinator's water, which stays the clearest line there.
        case sky(bar: Double)
        case open
        /// The same small, where it stands for the thread among others.
        case tile
        /// Behind the messages, from the band down.
        case ground
        /// Over the lower edge of an open header's pictures.
        case foot
        /// Over their upper edge, for the clock and the bar.
        case top
    }

    /// Nil for the colour alone.
    var texture: Texture?
    var place: Place
    var hue: Int
    var isDark: Bool
    /// Apple Vision Pro's windows are drawn anew at every angle. What's too fine shimmers.
    var isOnGlass = false
    var size: CGSize
    var scale: Double
    /// What it shows where there's no picture.
    var outline = Outline.peak
    /// All textures it's made of there, the largest first. Empty if it's only one.
    var parts: [ThreadDrawing.Part] = []
    /// Where the pieces lie, so that no two threads have them at the same places.
    var seed = 0
    /// How deep the colour goes in a part of a mixture; nil if it isn't one.
    var reach: SIMD2<Float>?

    /// How far the ground's texture goes, ever weaker.
    static let groundHeight = 150.0
    static let footHeight = 30.0

    /// A thread's drawing small. It's the same at every size, only finer or coarser.
    static func tile(
        _ drawing: ThreadDrawing, isPlain: Bool = false, hue: Int, isDark: Bool, side: Double, scale: Double
    ) -> Self {
        var art = Self(
            texture: nil, place: .tile, hue: hue, isDark: isDark,
            size: CGSize(width: tileSide, height: tileSide), scale: side * scale / tileSide)
        art.take(drawing, isPlain: isPlain)
        return art
    }

    /// - Parameter isPlain: whether there's only its colour and outline, for who wants more contrast.
    mutating func take(_ drawing: ThreadDrawing, isPlain: Bool) {
        outline = drawing.outline
        guard !isPlain else { return }
        texture = drawing.texture
        parts = drawing.parts.count > 1 ? drawing.parts : []
        seed = drawing.seed
    }
    private static let tileSide = 60.0

    var width: Int { Self.pixels(size.width, scale) }
    var height: Int { Self.pixels(size.height, scale) }
    /// A scale that isn't whole may be off by a trace.
    private static func pixels(_ points: Double, _ scale: Double) -> Int {
        Int((points * scale - 0.001).rounded(.up))
    }
    var name: String {
        let mixture = parts.map { "\($0.texture.rawValue):\($0.tenths)" }.joined(separator: "+")
        return "\(texture?.rawValue ?? -1) \(mixture) \(seed) \(place) \(hue) \(isDark) \(isOnGlass)"
            + " \(width)x\(height) \(scale) \(outline.rawValue)"
    }

    /// - Parameter picture: what a band shows, as large as this.
    func image(_ picture: Pixels? = nil) -> CGImage? {
        guard width > 0, height > 0, scale > 0 else { return nil }
        if let picture, picture.width != width || picture.height != height { return nil }
        let pixels: Pixels? =
            switch place {
            case .ground: ground()
            case .foot: foot()
            case .top: picture.map { texture == .ribs ? ribs(under($0, bar: size.height - 4)) : shade($0) }
            case .band(let bar), .sky(let bar): band(picture, bar: bar)
            case .open, .tile: band(nil, bar: 0)
            }
        return pixels?.image
    }

    func band(_ picture: Pixels?, bar: Double) -> Pixels {
        if picture == nil, parts.count > 1 { return mixture() }
        return switch texture {
        case .print: print(picture)
        case .ribs: ribs(picture.map { under($0, bar: bar) })
        case .grain, nil: grain(picture.map { under($0, bar: bar) })
        case let texture?:
            // In pieces, a picture couldn't be told any more.
            if let picture {
                framed(under(picture, bar: bar))
            } else {
                switch texture {
                case .paper: layers(isWash: false)
                case .wash: layers(isWash: true)
                case .chalk: chalk()
                case .mosaic: mosaic()
                case .facets: facets()
                case .knit: knit()
                default: painted(pattern())
                }
            }
        }
    }

    // MARK: - Colours

    private typealias Tone = (at: Float, lightness: Double, chroma: Double, turn: Double)

    /// From what's calm to the middle of the hill.
    private var tones: [Tone] {
        if !isDark {
            [
                (0, 0.915, 0.030, -10), (0.26, 0.85, 0.060, -10), (0.5, 0.735, 0.098, -4),
                (0.74, 0.645, 0.108, 2), (1, 0.555, 0.102, 7),
            ]
        } else if place == .open || place == .tile {
            [
                (0, 0.215, 0.026, -8), (0.26, 0.315, 0.062, -10), (0.5, 0.455, 0.092, -4),
                (0.74, 0.61, 0.098, 2), (1, 0.49, 0.100, 8),
            ]
        } else {
            // Nothing lighter than this may lie under white signs.
            [
                (0, 0.215, 0.026, -8), (0.26, 0.30, 0.062, -10), (0.5, 0.39, 0.086, -4),
                (0.74, 0.45, 0.090, 2), (1, 0.41, 0.090, 8),
            ]
        }
    }

    func colour(_ lightness: Double, _ chroma: Double, _ turn: Double = 0) -> SIMD3<Float> {
        Oklab.screen(lightness, chroma, Double(hue) + turn)
    }

    /// As in `SkyColours`.
    private var groundColour: SIMD3<Float> { isDark ? colour(0.165, 0.014) : colour(0.970, 0.007) }
    private var bubble: SIMD3<Float> { isDark ? colour(0.315, 0.045) : colour(0.905, 0.034) }
    private var tint: SIMD3<Float> { isDark ? colour(0.215, 0.030) : colour(0.948, 0.017) }
    var glow: SIMD3<Float> { isDark ? colour(0.278, 0.037) : colour(0.921, 0.027) }

    /// With fewer steps there'd be rings.
    /// - Parameter turn: for another colour that's as light at each depth.
    func ramp(_ turn: Double = 0) -> [SIMD3<Float>] {
        let tones = tones
        return (0..<Self.steps).map { step in
            let at = Float(step) / Float(Self.steps - 1)
            let next = tones.dropFirst().firstIndex { $0.at >= at } ?? tones.count - 1
            let (from, to) = (tones[next - 1], tones[next])
            let share = Double((at - from.at) / (to.at - from.at))
            func between(_ one: Double, _ other: Double) -> Double { one + (other - one) * share }
            return colour(
                between(from.lightness, to.lightness), between(from.chroma, to.chroma),
                between(from.turn, to.turn) + turn)
        }
    }
    private static let steps = 2048

    // MARK: - The hill

    /// How deep in the thread's outline a place is, from 0 to 1.
    struct Hill: Sendable {
        let outline: Outline
        let isSky: Bool
        let width, height: Float
        /// Where a hill begins at each pixel from the left, as a share of the height.
        let edges: [Float]
        let soft: Float
        let reach: SIMD2<Float>?

        func depth(_ x: Int, _ y: Float) -> Float {
            let depth = clamp(slope(x, y))
            return reach.map { mix($0.x, $0.y, depth) } ?? depth
        }

        /// The same, going on above the outline and below its end.
        func slope(_ x: Int, _ y: Float) -> Float {
            let y = y / height
            if isSky { return smooth(0.10, 1.25, y) * 0.62 }
            if edges.isEmpty {
                // On a wide header a sun would become an egg.
                return outline.slope(Float(x) / width, y, soft: soft, wide: min(1.6, width / height))
            }
            return (y - edges[min(max(x, 0), edges.count - 1)]) / soft + 0.28
        }
    }

    var hill: Hill {
        let shape: (top: Float, rise: Float, soft: Float) =
            place == .tile ? (0.20, 0.52, texture == .print ? 0.42 : 0.30) : place == .open ? (0.24, 0.40, 0.46) : isOnGlass ? (0.10, 0.55, 0.95) : (0.16, 0.52, 0.92)
        let heights = outline.heights
        var isSky = false
        if case .sky = place { isSky = true }
        return Hill(
            outline: outline, isSky: isSky, width: Float(width), height: Float(height),
            edges: heights.map { heights in
                (0..<width).map {
                    shape.top + shape.rise * (1 - Self.height(heights, at: Float($0) / Float(width)))
                }
            } ?? [],
            soft: shape.soft, reach: reach)
    }

    /// A smooth line through the points.
    static func height(_ points: [Float], at share: Float) -> Float {
        let place = clamp(share) * Float(points.count - 1)
        let index = min(points.count - 2, Int(place))
        let t = place - Float(index)
        func point(_ index: Int) -> Float { points[min(max(index, 0), points.count - 1)] }
        let (a, b, c, d) = (point(index - 1), point(index), point(index + 1), point(index + 2))
        let linear = (c - a) * t
        let square = (2 * a - 5 * b + 4 * c - d) * t * t
        let cube = (3 * b - a - 3 * c + d) * t * t * t
        return clamp(0.5 * (2 * b + linear + square + cube))
    }

    // MARK: - Grain

    /// Between about -1 and 1, mostly close to 0, and always the same at a place.
    struct Noise {
        let cell: Int
        let coarse, fine: Float

        init(scale: Double, isOnGlass: Bool) {
            cell = max(1, Int((scale * (isOnGlass ? 1.5 : 0.67)).rounded()))
            (coarse, fine) = isOnGlass ? (0.8, 0) : (0.62, 0.38)
        }

        func callAsFunction(_ x: Int, _ y: Int) -> Float {
            let large = Self.smooth(x / cell, y / cell, 1) * coarse
            return fine == 0 ? large : large + Self.smooth(x, y, 11) * fine
        }

        private static func smooth(_ x: Int, _ y: Int, _ seed: UInt32) -> Float {
            (at(x, y, seed) + at(x, y, seed + 1) + at(x, y, seed + 2) - 1.5) / 0.75
        }

        static func at(_ x: Int, _ y: Int, _ seed: UInt32) -> Float {
            var hash =
                UInt32(truncatingIfNeeded: x) &* 374_761_393 &+ UInt32(truncatingIfNeeded: y)
                &* 668_265_263 &+ seed &* 1_274_126_177
            hash = (hash ^ (hash >> 13)) &* 1_274_126_177
            return Float(hash ^ (hash >> 16)) / 4_294_967_296
        }
    }

    /// Also draws the colour alone.
    private func grain(_ picture: Pixels?) -> Pixels {
        let (noise, hill, ramp, end) = (Noise(scale: scale, isOnGlass: isOnGlass), hill, ramp(), glow)
        let hasGrain = texture == .grain
        var crumbles = false
        if hasGrain, reach == nil, case .band = place { crumbles = true }
        let edge = 19 * Float(scale)
        return Pixels(width: width, height: height) { x, y in
            let n = hasGrain ? noise(x, y) : 0
            var colour: SIMD3<Float>
            if let picture {
                colour = picture[x, y] + n * 2.5
            } else {
                let depth = hill.depth(x, Float(y))
                let strength = 0.125 * smooth(0, 0.10, depth) * (1 - 0.55 * smooth(0.62, 1, depth))
                colour = ramp[Int((clamp(depth + n * strength) * Float(Self.steps - 1)).rounded())]
            }
            let below = (Float(y) - Float(height) + edge) / edge
            if crumbles, below > 0 {
                let share = below + n * 0.40 * sin(.pi * below) * (1 - below * 0.5)
                colour += (end - colour) * smooth(0.12, 0.95, share)
            }
            return colour
        }
    }

    // MARK: - Print

    /// Dots in two grids, one between the other. Their middles don't move with the size of
    /// what they're printed on.
    private struct Dots {
        let step, most: Float
        let columns: Int
        var radii: [[Float]] = []

        init(
            step: Double, reach: Double, width: Int, height: Int, shift: Float = 0,
            radius: (_ x: Float, _ y: Float) -> Float
        ) {
            self.step = Float(step)
            most = Float(step * reach)
            columns = Int(Double(width) / step) + 4
            let rows = Int(Double(height) / step) + 4
            for grid in 0..<2 {
                let offset = Float(grid) * self.step / 2
                var radii = [Float](repeating: 0, count: columns * rows)
                for row in 0..<rows {
                    for column in 0..<columns {
                        radii[row * columns + column] =
                            radius(
                                (Float(column) - 0.5) * self.step + offset - shift,
                                (Float(row) - 0.5) * self.step + offset) * most
                    }
                }
                self.radii.append(radii)
            }
        }

        /// How much of a pixel is ink.
        func ink(_ x: Float, _ y: Float) -> Float {
            var ink: Float = 0
            for grid in 0..<2 {
                let offset = Float(grid) * step / 2
                let column = ((x - offset) / step).rounded(.down)
                let row = ((y - offset) / step).rounded(.down)
                let radius = radii[grid][(Int(row) + 1) * columns + Int(column) + 1]
                let across = x - offset - (column + 0.5) * step
                let down = y - offset - (row + 0.5) * step
                ink = max(ink, clamp(radius - (across * across + down * down).squareRoot() + 0.5))
            }
            return ink
        }
    }

    private func print(_ picture: Pixels?) -> Pixels {
        let paper: SIMD3<Float>
        let ink: SIMD3<Float>
        let second: SIMD3<Float>
        switch (picture != nil, isDark) {
        case (true, false):
            (paper, ink, second) = (colour(0.935, 0.026, -6), colour(0.80, 0.062, -4), colour(0.655, 0.075))
        case (true, true):
            (paper, ink, second) = (colour(0.20, 0.024, -6), colour(0.33, 0.055, -4), colour(0.445, 0.070))
        case (false, false):
            (paper, ink, second) = (
                colour(0.92, 0.029, -10), colour(0.725, 0.100, -4), colour(0.60, 0.108, 5)
            )
        case (false, true) where place == .tile:
            // Alone it has to be as light as the other two.
            (paper, ink, second) = (colour(0.215, 0.026, -8), colour(0.45, 0.092, -6), colour(0.61, 0.098, 4))
        case (false, true):
            (paper, ink, second) = (colour(0.205, 0.026, -8), colour(0.36, 0.078, -6), colour(0.45, 0.092, 4))
        }
        // A picture needs finer dots to be told.
        let step = (picture != nil ? (isOnGlass ? 5 : 3) : isOnGlass ? 8.0 : 6) * scale
        let strength: (Float, Float) -> Float
        if let picture {
            let soft = picture.blurred(1.2 * scale)
            let range = soft.lights
            strength = { x, y in
                let light = clamp(
                    (soft.light(Int(x.rounded()), Int(y.rounded())) - range.lowerBound)
                        / max(1, range.upperBound - range.lowerBound))
                return isDark ? light : 1 - light
            }
        } else {
            let hill = hill
            strength = { hill.depth(Int($0.rounded()), $1) }
        }
        let isPicture = picture != nil
        let first = Dots(step: step, reach: 0.72 * 0.78, width: width, height: height) {
            let strength = strength($0, $1)
            return clamp(isPicture ? (strength - 0.05) / 0.6 : (strength - 0.03) / 0.55).squareRoot()
        }
        let shift = Float(step / 2)
        let over = Dots(step: step, reach: 0.72 * 0.78, width: width, height: height, shift: shift) {
            (clamp((strength($0, $1) - 0.56) / 0.5) * 0.8).squareRoot()
        }
        return Pixels(width: width, height: height) { x, y in
            let (x, y) = (Float(x) + 0.5, Float(y) + 0.5)
            let one = first.ink(x, y)
            let other = over.ink(x + shift, y)
            let colour = paper + (ink - paper) * one
            return colour + (second - colour) * (other * (one > 0.5 ? 1 : one))
        }
    }

    // MARK: - Ribs

    /// As wide as the window, they're at the same places in the band and below it.
    private var ribs: (width: Int, start: Int) {
        let rib = max(4, Int(((place == .tile ? 12 : size.width > 500 ? 26 : 20.1) * scale).rounded()))
        return (rib, Int((Double(width % rib) / 2).rounded()) - rib)
    }

    private func ribs(_ picture: Pixels?) -> Pixels {
        struct Column {
            var shift: Float = 0
            var from: [Int] = []
            var dark: Float = 1
            var shine: Float = 0
        }
        let (hill, ramp, ribs) = (hill, ramp(), ribs)
        let isPicture = picture != nil
        let isPaper = !isDark && !isPicture
        let lit: Float = (hill.isSky ? 0.55 : 0.9) * (isPaper ? 1 : 1.25)
        let white = SIMD3<Float>(repeating: isDark || isPicture ? 255 : 246)
        let rib = Float(ribs.width)
        let columns = (0..<width).map { x -> Column in
            let place = Float(x - ribs.start) / rib
            let share = place - place.rounded(.down)
            let middle = (place.rounded(.down) + 0.5) * rib + Float(ribs.start)
            let bend = share - 0.5
            // Glass this thick shows more than what's right behind it.
            let looks: [Float] = isPicture ? [-0.06, -0.03, 0, 0.03, 0.06] : [0]
            return Column(
                shift: bend * rib * 0.9 + bend * bend * rib * 2,
                from: looks.map {
                    min(width - 1, max(0, Int((middle + (bend + $0) * rib * 2.6).rounded())))
                },
                dark: 1 - 0.12 * lit * (1 - smooth(0, 0.24, share)),
                shine: 0.30 * lit * smooth(0.66, 0.97, share) * (isPaper ? 1 : 0.32)
                    * (isPicture ? 0.45 : 0.6))
        }
        return Pixels(width: width, height: height) { x, y in
            let column = columns[x]
            var colour = SIMD3<Float>.zero
            if let picture {
                for x in column.from { colour += picture[x, y] }
                colour /= Float(column.from.count)
            } else {
                let depth = hill.depth(column.from[0], Float(y) - (hill.isSky ? 0 : column.shift))
                colour = ramp[Int((depth * Float(Self.steps - 1)).rounded())]
            }
            colour *= column.dark
            return colour + (white - colour) * column.shine
        }
    }

    // MARK: - Below the band

    private func ground() -> Pixels {
        let (from, to) = (groundColour, bubble)
        let onGlass = colour(0.30, 0.05)
        let noise = Noise(scale: scale, isOnGlass: isOnGlass)
        let ribs = ribs
        let shine = (0..<width).map { x -> Float in
            let place = Float(x - ribs.start) / Float(ribs.width)
            let share = place - place.rounded(.down)
            return 1 - smooth(0, 0.34, share) - 0.75 * smooth(0.5, 0.97, share)
        }
        let whole = Float(height)
        let dots = Dots(step: (isOnGlass ? 8 : 6) * scale, reach: 0.36, width: width, height: height) {
            clamp(1 - $1 / (whole * 0.86)).squareRoot()
        }
        // On glass there's only the colour, and what's behind it shows.
        let strong: (glow: Float, grain: Float, dots: Float, ribs: Float) =
            isOnGlass ? (0.5, 0.16, 0.30, 0.30) : (0.75, 0.44, 0.42, 0.42)
        let trace = trace()
        let layers = texture == .paper || texture == .wash ? lastLayers(isWash: texture == .wash) : nil
        let traced: Float = isOnGlass ? 0.6 : 1
        let rows = (0..<height).map { y -> (glow: Float, fade: Float) in
            (strong.glow * clamp(1 - Float(y) / Float(110 * scale)), pow(1 - Float(y) / whole, 1.3))
        }
        return Pixels(width: width, height: height, hasAlpha: isOnGlass) { x, y in
            let (glow, fade) = rows[y]
            var share = glow
            switch texture {
            case .grain: share += noise(x, y) * strong.grain * fade
            case .print:
                share =
                    share * 0.62 + dots.ink(Float(x) + 0.5, Float(y) + 0.5) * strong.dots
                    * (0.35 + 0.65 * fade)
            case .ribs: share += shine[x] * strong.ribs * fade
            case .paper, .wash: share = (layers?(x, y) ?? 0) * traced
            case nil: break
            default: share += trace(x, y) * traced * fade
            }
            if texture != .grain { share += (Noise.at(x, y, 5) - 0.5) * 0.02 * fade }
            if isOnGlass { return SIMD4(onGlass, clamp(share)) }
            return SIMD4(from + (to - from) * min(1.2, max(0, share)), 1)
        }
    }

    // MARK: - Over the pictures of an open header

    private func foot() -> Pixels {
        let noise = Noise(scale: scale, isOnGlass: isOnGlass)
        let whole = Float(height)
        let dots = Dots(step: (isOnGlass ? 8 : 6) * scale, reach: 0.72, width: width, height: height) {
            clamp($1 / whole).squareRoot()
        }
        let frayed = frayed(from: 0)
        return Pixels(width: width, height: height, hasAlpha: true) { x, y in
            let down = Float(y) / whole
            let cover: Float =
                switch texture {
                case .grain:
                    smooth(0.12, 0.88, clamp(down * 1.25 - 0.12 + noise(x, y) * 0.34 * sin(.pi * down)))
                case .print: dots.ink(Float(x) + 0.5, Float(y) + 0.5)
                case .ribs, nil: 0
                default: frayed(x, y).cover
                }
            return SIMD4(tint, cover)
        }
    }

    /// How light a picture may be under white signs, over a large part and at a single spot.
    /// White at 88 % on the bar's glass has a contrast of 4.5 there.
    private static let most: (part: Float, spot: Float) = (0.325, 0.355)

    /// By how much it's darker at a place for that, and only where it's light.
    private func shadow(_ picture: Pixels, bar: Double) -> (Int, Int) -> Float {
        let lights = Lights(picture, cell: Int((9 * scale).rounded()))
        let end = Float(bar * scale)
        let (from, to) = (end - 12 * Float(scale), end + 4 * Float(scale))
        return { x, y in
            let share = 1 - smooth(from, to, Float(y))
            guard share > 0 else { return 1 }
            let spot = max(0.01, picture.light(x, y) / 255)
            let part = max(0.01, lights.around(x, y) * 1.06)
            return 1 + (min(1, Self.most.part / part, Self.most.spot / spot) - 1) * share
        }
    }

    /// A band's picture, a little out of focus for what's over it.
    private func under(_ picture: Pixels, bar: Double) -> Pixels {
        guard bar > 0 else { return texture == .ribs ? picture.blurred(2.2 * scale) : picture }
        let soft = picture.blurred((texture == .ribs ? 2.2 : 1) * scale)
        let shadow = shadow(soft, bar: bar)
        return Pixels(width: width, height: height) { x, y in soft[x, y] * shadow(x, y) }
    }

    /// The pictures stay as they are below it.
    private func shade(_ picture: Pixels) -> Pixels {
        let shadow = shadow(picture, bar: size.height - 4)
        return Pixels(width: width, height: height, hasAlpha: true) { x, y in
            SIMD4(0, 0, 0, 1 - shadow(x, y))
        }
    }
}

/// How light a picture is around each place.
private struct Lights {
    let cell: Float
    let columns, rows: Int
    var lights: [Float]

    init(_ picture: Pixels, cell: Int) {
        let cell = max(1, cell)
        self.cell = Float(cell)
        columns = (picture.width + cell - 1) / cell
        rows = (picture.height + cell - 1) / cell
        lights = .init(repeating: 0, count: columns * rows)
        var counts = lights
        for y in stride(from: 0, to: picture.height, by: 2) {
            for x in stride(from: 0, to: picture.width, by: 2) {
                let index = y / cell * columns + x / cell
                lights[index] += picture.light(x, y) / 255
                counts[index] += 1
            }
        }
        for index in lights.indices { lights[index] /= max(1, counts[index]) }
    }

    func around(_ x: Int, _ y: Int) -> Float {
        let (x, y) = (Float(x) / cell - 0.5, Float(y) / cell - 0.5)
        let (left, top) = (x.rounded(.down), y.rounded(.down))
        func light(_ column: Int, _ row: Int) -> Float {
            lights[min(max(row, 0), rows - 1) * columns + min(max(column, 0), columns - 1)]
        }
        let (column, row) = (Int(left), Int(top))
        let above = light(column, row) + (light(column + 1, row) - light(column, row)) * (x - left)
        let below =
            light(column, row + 1) + (light(column + 1, row + 1) - light(column, row + 1)) * (x - left)
        return above + (below - above) * (y - top)
    }
}

/// Red, green, blue and alpha, from 0 to 255 in sRGB.
struct Pixels: Sendable {
    let width, height: Int
    private(set) var bytes: [UInt8]

    fileprivate init(
        width: Int, height: Int, hasAlpha: Bool, _ colour: (_ x: Int, _ y: Int) -> SIMD4<Float>
    ) {
        (self.width, self.height) = (width, height)
        bytes = .init(unsafeUninitializedCapacity: width * height * 4) { bytes, count in
            var index = 0
            for y in 0..<height {
                for x in 0..<width {
                    var pixel = colour(x, y)
                    let alpha = pixel.w
                    pixel *= alpha
                    pixel.w = alpha * 255
                    let whole = SIMD4<UInt8>(
                        clamping: SIMD4<Int32>(pixel.rounded(.toNearestOrAwayFromZero)))
                    for part in 0..<4 { bytes[index + part] = whole[part] }
                    index += 4
                }
            }
            count = index
        }
    }

    init(width: Int, height: Int, _ colour: (_ x: Int, _ y: Int) -> SIMD3<Float>) {
        self.init(width: width, height: height, hasAlpha: false) { SIMD4(colour($0, $1), 1) }
    }

    /// What's drawn there, from the top left.
    init?(width: Int, height: Int, drawing: (CGContext) -> Void) {
        guard width > 0, height > 0 else { return nil }
        (self.width, self.height) = (width, height)
        bytes = .init(repeating: 0, count: width * height * 4)
        let isDrawn = bytes.withUnsafeMutableBytes { bytes in
            guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                let context = CGContext(
                    data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8,
                    bytesPerRow: width * 4, space: space,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return false }
            context.interpolationQuality = .high
            drawing(context)
            return true
        }
        guard isDrawn else { return nil }
    }

    var image: CGImage? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
            let provider = CGDataProvider(data: Data(bytes) as CFData)
        else { return nil }
        return CGImage(
            width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
            space: space, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    subscript(x: Int, y: Int) -> SIMD3<Float> {
        let index = (y * width + x) * 4
        return SIMD3(Float(bytes[index]), Float(bytes[index + 1]), Float(bytes[index + 2]))
    }

    /// How light it looks, from 0 to 255.
    func light(_ x: Int, _ y: Int) -> Float {
        let colour = self[min(max(x, 0), width - 1), min(max(y, 0), height - 1)]
        return 0.2126 * colour.x + 0.7152 * colour.y + 0.0722 * colour.z
    }

    /// From dark to light, without the few at the ends.
    fileprivate var lights: ClosedRange<Float> {
        let some = stride(from: 0, to: width * height, by: 37).map { light($0 % width, $0 / width) }.sorted()
        return some[some.count * 3 / 100]...some[some.count * 97 / 100]
    }

    /// - Parameter radius: the deviation, in pixels.
    fileprivate func blurred(_ radius: Double) -> Pixels {
        // Twice a box, which is as wide as a bell of that deviation.
        let box = UInt32((6 * radius * radius + 1).squareRoot().rounded())
        guard box > 1 else { return self }
        var from = bytes
        var blurred = self
        let failure = from.withUnsafeMutableBytes { from in
            blurred.bytes.withUnsafeMutableBytes { to in
                func buffer(_ bytes: UnsafeMutableRawBufferPointer) -> vImage_Buffer {
                    vImage_Buffer(
                        data: bytes.baseAddress, height: vImagePixelCount(height),
                        width: vImagePixelCount(width), rowBytes: width * 4)
                }
                var (source, target) = (buffer(from), buffer(to))
                return vImageTentConvolve_ARGB8888(
                    &source, &target, nil, 0, 0, box * 2 - 1, box * 2 - 1, nil,
                    vImage_Flags(kvImageEdgeExtend))
            }
        }
        return failure == kvImageNoError ? blurred : self
    }
}
