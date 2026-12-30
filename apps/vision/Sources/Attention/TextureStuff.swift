import Foundation

/// What the textures are made of that lay, cut, rub, set, fold or knit the colour. Places are
/// in pixels from the top left, and each pattern is the same at a place whatever is around it.
extension TextureArt {
    /// Large patterns shimmer less where a window is drawn anew at every angle.
    var grown: Float { Float(scale) * (isOnGlass ? 1.4 : 1) }

    /// How far the colour goes. In the dark the lightest one comes before the last, and small it has
    /// to do for the whole outline.
    var deepest: Float { place == .tile && isDark ? 0.76 : 1 }

    /// Where the pieces of a texture without a grid begin.
    private var start: Float { Float(seed % 97) }

    // MARK: - Noise

    /// Without steps, from 0 to 1.
    static func waves(_ x: Float, _ y: Float, _ seed: UInt32) -> Float {
        let (left, top) = (x.rounded(.down), y.rounded(.down))
        let (column, row) = (Int(left), Int(top))
        let (across, down) = (smooth(0, 1, x - left), smooth(0, 1, y - top))
        func at(_ x: Int, _ y: Int) -> Float { Noise.at(x, y, seed) }
        let above = mix(at(column, row), at(column + 1, row), across)
        let below = mix(at(column, row + 1), at(column + 1, row + 1), across)
        return mix(above, below, down)
    }

    /// The same with ever smaller ones in it, as a torn edge has them.
    static func ragged(_ x: Float, _ y: Float, _ seed: UInt32) -> Float {
        waves(x, y, seed) * 0.5 + waves(x * 2.03, y * 2.03, seed + 1) * 0.27
            + waves(x * 4.1, y * 4.1, seed + 2) * 0.15 + waves(x * 8.2, y * 8.2, seed + 3) * 0.08
    }

    // MARK: - Paper and wash

    /// Paper's fibres, about from -1.5 to 1.5.
    private func fibres(_ x: Int, _ y: Int) -> Float {
        let (across, down) = (Float(x) / grown, Float(y) / grown)
        let cell = isOnGlass ? 3 : 2
        return Noise.at(x / cell, y / cell, 3) + Self.waves(across / 1.6, down / 1.6, 4)
            + Self.waves(across / 6, down / 2, 6) - 1.5
    }

    /// Sheets of paper, one on the other, or as many layers of thin paint.
    func layers(isWash: Bool) -> Pixels {
        let (hill, ramp) = (hill, ramp())
        let (points, start) = (Float(scale), start)
        /// How much deeper a point further down is.
        let point = 1 / (hill.soft * Float(size.height))
        let starts: [Float] = [0.10, 0.30, 0.50, 0.70, 0.88]
        let tones = [0, 0.24, 0.45, 0.66, 0.86, 1].map { $0 * deepest }
        let wide: Float = isWash ? 46 : 70
        let edges = starts.indices.map { layer in
            (0..<width).map { x in
                let wave = Self.ragged(
                    Float(x) / points / wide + Float(layer) * 7 + start, 0.5, 50 + 10 * UInt32(layer))
                return ((wave - 0.5) * (isWash ? 0.20 : 0.16) - starts[layer]) / point
            }
        }
        let shade: (cast: Float, rim: Float, fibre: Float) = isDark ? (0.34, 0.10, 2.6) : (0.17, 0.30, 4)
        return Pixels(width: width, height: height) { x, y in
            var deep = hill.slope(x, Float(y)) / point
            let (across, down) = (Float(x) / points, Float(y) / points)
            if isWash { deep += (Self.ragged(across / 40 + start, down / 40, 90) - 0.5) * 0.22 / point }
            // How far below the last edge it is, and how far above the next one, in points.
            var (layer, past, next) = (0, Float(99), Float(99))
            for (index, edge) in edges.enumerated() {
                let below = deep + edge[x]
                if below > 0 {
                    layer = index + 1
                    past = below
                } else {
                    next = min(next, -below)
                }
            }
            let fibre = fibres(x, y)
            if isWash {
                // Paint gathers where it ends.
                let pool = 0.10 * exp(-past / 1.5) + 0.05 * exp(-past / 7)
                let clouds = (Self.waves(across / 24 + start, down / 24, 70) - 0.5) * 0.14
                let bare: Float = layer == 0 ? 0.3 : 1
                return Self.tone(ramp, tones[layer] + pool + (clouds + fibre * 0.028) * bare)
            }
            var colour = Self.tone(ramp, tones[layer]) * (1 - shade.cast * exp(-next / 2.6))
            if past < 0.8 { colour += (SIMD3(repeating: 255) - colour) * shade.rim }
            return colour + fibre * shade.fibre
        }
    }

    static func tone(_ ramp: [SIMD3<Float>], _ depth: Float) -> SIMD3<Float> {
        ramp[Int((clamp(depth) * Float(ramp.count - 1)).rounded())]
    }

    // MARK: - Chalk

    /// Strokes from the lower left to the upper right on rough paper, about from -1 to 1.
    private func stroke(_ x: Int, _ y: Int) -> Float {
        let (x, y) = (Float(x) / grown, Float(y) / grown)
        let along = x * 0.83 + y * 0.56
        let across = y * 0.83 - x * 0.56
        return
            (Self.waves(along / 15, across / 0.95, 41) * 0.55 + Self.waves(along / 5, across / 0.6, 42) * 0.30
            + Noise.at(Int(x * 1.5), Int(y * 1.5), 43) * 0.15 - 0.5) * 2
    }

    func chalk() -> Pixels {
        let (hill, ramp, deepest) = (hill, ramp(), deepest)
        return Pixels(width: width, height: height) { x, y in
            let depth = hill.depth(x, Float(y))
            let on = smooth(-0.16, 0.16, depth * 1.25 - 0.42 + stroke(x, y) * 0.62)
            let rubbed = min(1, depth * 0.62 + 0.36)
            return Self.tone(ramp, mix(depth * 0.45, rubbed, on * smooth(0.02, 0.16, depth)) * deepest)
        }
    }

    // MARK: - Mosaic

    /// Stones around the points of a shaken grid.
    private struct Stones {
        let side: Float
        let columns, rows: Int
        let middles: [SIMD2<Float>]

        init(side: Float, width: Int, height: Int, seed: Int) {
            self.side = side
            columns = Int(Float(width) / side) + 6
            rows = Int(Float(height) / side) + 5
            middles = (0..<columns * rows).map { [columns] index in
                let (column, row) = (index % columns - 3, index / columns - 2)
                let shake = SIMD2(Noise.at(column + seed, row, 21), Noise.at(column + seed, row, 22)) - 0.5
                let start = SIMD2(Float(column) + 0.5 + (row.isMultiple(of: 2) ? 0 : 0.5), Float(row) + 0.5)
                return (start + shake * 0.62) * side
            }
        }

        /// The stone at a place, and how far it is to the middle of the joint around it.
        func at(_ x: Int, _ y: Int) -> (stone: Int, edge: Float) {
            let place = SIMD2(Float(x) + 0.5, Float(y) + 0.5)
            let (column, row) = (Int(place.x / side) + 3, Int(place.y / side) + 2)
            var (first, second) = (Float.infinity, Float.infinity)
            var (stone, other) = (0, 0)
            for row in row - 1...row + 1 {
                for index in row * columns + column - 2...row * columns + column + 1 {
                    let way = middles[index] - place
                    let far = (way * way).sum()
                    if far < first {
                        (second, other) = (first, stone)
                        (first, stone) = (far, index)
                    } else if far < second {
                        (second, other) = (far, index)
                    }
                }
            }
            let between = middles[stone] - middles[other]
            return (stone, (second - first) / (2 * (between * between).sum().squareRoot()))
        }
    }

    private var stones: Stones {
        Stones(side: (place == .tile ? 10 : 8.5) * grown, width: width, height: height, seed: seed % 97)
    }
    /// How much of a pixel is stone rather than joint.
    private func isStone(_ edge: Float) -> Float {
        clamp((edge - (place == .tile ? 0.25 : 0.42) * grown) / 1.1 + 0.5)
    }

    func mosaic() -> Pixels {
        let (hill, ramp, stones) = (hill, ramp(), stones)
        let joint = isDark ? colour(0.17, 0.018, -8) : colour(0.945, 0.020, -10)
        let colours = stones.middles.enumerated().map { index, middle in
            let depth = hill.depth(Int(middle.x), middle.y)
            let other = (Noise.at(index % stones.columns + seed % 97, index / stones.columns, 5) - 0.5) * 0.17
            return Self.tone(ramp, (depth * 0.94 + other * smooth(-0.3, 0.25, depth) + 0.02) * deepest)
        }
        return Pixels(width: width, height: height) { x, y in
            let (stone, edge) = stones.at(x, y)
            return joint + (colours[stone] - joint) * isStone(edge)
        }
    }

    // MARK: - Facets

    /// Triangles between the points of a shaken grid.
    private struct Folds {
        let columns, rows: Int
        let corners: [SIMD2<Float>]
        let side, step: Float

        init(side: Float, width: Int, height: Int, seed: Int) {
            self.side = side
            step = side * 0.86
            columns = Int(Float(width) / side) + 7
            rows = Int(Float(height) / step) + 6
            corners = (0..<columns * rows).map { [columns, step] index in
                let (column, row) = (index % columns - 3, index / columns - 2)
                let shake = SIMD2(Noise.at(column + seed, row, 31), Noise.at(column + seed, row, 32)) - 0.5
                let start = SIMD2(Float(column) + (row.isMultiple(of: 2) ? 0 : 0.5), Float(row))
                return (start + shake * 0.62) * SIMD2(side, step)
            }
        }

        var count: Int { corners.count * 2 }

        private func triangle(_ index: Int) -> (SIMD2<Float>, SIMD2<Float>, SIMD2<Float>) {
            let from = index / 2
            let shift = (from / columns).isMultiple(of: 2) ? 0 : 1
            let below = min(from + columns + shift, corners.count - 2)
            return index.isMultiple(of: 2)
                ? (corners[from], corners[min(from + 1, corners.count - 1)], corners[below])
                : (corners[min(from + 1, corners.count - 1)], corners[below + 1], corners[below])
        }

        func middle(_ index: Int) -> SIMD2<Float> {
            let (a, b, c) = triangle(index)
            return (a + b + c) / 3
        }

        /// The triangle at a place.
        func at(_ x: Int, _ y: Int) -> Int {
            let place = SIMD2(Float(x) + 0.5, Float(y) + 0.5)
            let (column, row) = (Int(place.x / side) + 3, Int(place.y / step) + 2)
            func isInside(_ from: SIMD2<Float>, _ to: SIMD2<Float>) -> Bool {
                let (way, there) = (to - from, place - from)
                return way.x * there.y >= way.y * there.x
            }
            for row in [row, row - 1, row + 1] {
                for from in row * columns + column - 2...row * columns + column + 1 {
                    for index in [from * 2, from * 2 + 1] {
                        let (a, b, c) = triangle(index)
                        if isInside(a, b), isInside(b, c), isInside(c, a) { return index }
                    }
                }
            }
            return (row * columns + column) * 2
        }
    }

    private func folds(_ side: Double) -> Folds {
        Folds(side: Float(side * scale), width: width, height: height, seed: seed % 97)
    }
    /// In a small picture there have to be a few.
    private var fold: Double { place == .tile ? 16 : 27 }

    func facets() -> Pixels {
        let (hill, ramp, folds) = (hill, ramp(), folds(fold))
        let colours = (0..<folds.count).map { index in
            let middle = folds.middle(index)
            let depth = hill.depth(Int(middle.x), middle.y)
            let other = (Noise.at(index + seed % 97, 0, 7) - 0.5) * 0.24
            return Self.tone(ramp, (depth * 0.95 + other * smooth(-0.35, 0.3, depth) + 0.03) * deepest)
        }
        return Pixels(width: width, height: height) { x, y in colours[folds.at(x, y)] }
    }

    // MARK: - Knit

    /// Stitches, each a V, in columns.
    private struct Stitches {
        let across, down: Float

        /// The stitch at a place, how much yarn is there rather than a gap, and how far it
        /// stands out.
        func at(_ x: Int, _ y: Int) -> (column: Int, row: Int, yarn: Float, round: Float) {
            let place = (Float(x) + 0.5) / across
            let column = place.rounded(.down)
            let arm = abs(place - column - 0.5) * 2
            let fall = (Float(y) + 0.5) / down + arm * 0.62
            let row = fall.rounded(.down)
            let share = fall - row
            let yarn =
                min(smooth(0, 0.22, share), smooth(0, 0.22, 1 - share)) * smooth(0, 0.16, arm)
                * smooth(0, 0.14, 1 - arm)
            return (Int(column), Int(row), yarn, sin(.pi * share))
        }
    }

    private var stitches: Stitches { Stitches(across: 7 * grown, down: 5.4 * grown) }

    func knit() -> Pixels {
        let (hill, ramp, stitches) = (hill, ramp(), stitches)
        let yarns = [0, 0.24, 0.46, 0.70, 0.96].map { $0 * deepest }
        let columns = Int(Float(width) / stitches.across) + 1
        let rows = Int(Float(height) / stitches.down) + 3
        let colours = (0..<columns * rows).map { index in
            let (column, row) = (index % columns, index / columns)
            let depth = hill.depth(
                Int((Float(column) + 0.5) * stitches.across), (Float(row) + 0.2) * stitches.down)
            // The next yarn doesn't begin at once.
            let yarn = depth * 4.4 + 0.62 - Noise.at(column, row, 8) * 0.24
            return Self.tone(ramp, yarns[min(yarns.count - 1, Int(yarn))])
        }
        let (gap, light): (Float, Float) = isDark ? (0.70, 3) : (0.90, 5)
        return Pixels(width: width, height: height) { x, y in
            let stitch = stitches.at(x, y)
            return colours[stitch.row * columns + stitch.column] * mix(gap, 1, stitch.yarn)
                + light * stitch.round * stitch.yarn
        }
    }

    // MARK: - Below the band

    /// How much of its colour the texture adds to the ground at a place, before it gets weaker.
    /// Paper and wash lie there in layers instead.
    func trace() -> (Int, Int) -> Float {
        switch texture {
        case nil, .grain, .print, .ribs, .paper, .wash: return { _, _ in 0 }
        case .chalk: return { x, y in stroke(x, y) * 0.46 }
        case .mosaic:
            let stones = stones
            let tones = stones.middles.indices.map {
                (Noise.at($0 % stones.columns + seed % 97, $0 / stones.columns, 5) - 0.5) * 0.42
            }
            return { x, y in
                let (stone, edge) = stones.at(x, y)
                return tones[stone] - 0.34 * (1 - isStone(edge))
            }
        case .facets:
            let folds = folds(fold)
            return { x, y in (Noise.at(folds.at(x, y) + seed % 97, 0, 7) - 0.5) * 0.55 }
        case .knit:
            let stitches = stitches
            return { x, y in (stitches.at(x, y).yarn - 0.72) * 0.42 }
        default:
            // All of it as deep as the middle, for only the pattern to be left.
            var flat = self
            flat.reach = [0.5, 0.5]
            return trace(of: flat.pattern())
        }
    }

    /// The last three layers, which end above the ground's end.
    func lastLayers(isWash: Bool) -> (Int, Int) -> Float {
        let points = Float(scale)
        let wide: Float = isWash ? 46 : 70
        let strong: [Float] = [0.40, 0.25, 0.13]
        let edges = strong.indices.map { layer in
            (0..<width).map { x in
                let wave = Self.ragged(Float(x) / points / wide + Float(layer) * 9, 0.5, 80 + 10 * UInt32(layer))
                return 22 + Float(layer) * 40 + (wave - 0.5) * 26
            }
        }
        return { x, y in
            let (across, down) = (Float(x) / points, Float(y) / points)
            let bend = isWash ? (Self.ragged(across / 40, down / 40, 90) - 0.5) * 26 : 0
            var share: Float = 0
            for (layer, edge) in edges.enumerated() {
                let left = edge[x] + bend - down
                if left > 0 {
                    share += strong[layer]
                    if isWash { share += strong[layer] * 0.4 * exp(-left / 2) }
                } else if !isWash {
                    // What the sheet above it casts.
                    share += (isDark ? -0.4 : 0.6) * strong[layer] * exp(left / 2.6)
                }
            }
            return share
        }
    }

    // MARK: - A picture's lower edge

    /// How a picture ends: how much of a place is what's below it, and whether paper shows
    /// where it's torn. The picture itself stays as it is.
    /// - Parameter from: where that begins, in pixels.
    func frayed(from: Int) -> (Int, Int) -> (cover: Float, torn: Float) {
        let points = Float(scale)
        let reach = Float(height - from)
        /// From 0 where the edge begins to 1 at the end.
        func down(_ y: Float) -> Float { (y - Float(from)) / reach }
        /// Of what goes piece by piece, whether this one is gone.
        func isGone(_ middle: Float, _ piece: Int, _ row: Int) -> Bool {
            down(middle) > 0.40 + 0.5 * Noise.at(piece, row, 12)
        }
        switch texture {
        case .paper, .wash:
            let isWash = texture == .wash
            let line = (0..<width).map { x in
                let wave = Self.ragged(Float(x) / points / (isWash ? 22 : 26), 0.5, 100)
                return Float(height) - (isWash ? 11 + (wave - 0.5) * 16 : 7 + (wave - 0.5) * 9) * points
            }
            return { x, y in
                let below = (Float(y) - line[x]) / points
                if isWash {
                    let soft = (Self.ragged(Float(x) / points / 3, Float(y) / points / 3, 104) - 0.5) * 5
                    return (smooth(-3.5, 3.5, below + soft), 0)
                }
                return (below > 0 ? 1 : 0, below > -1.6 && below <= 0 ? 1 : 0)
            }
        case .chalk:
            return { x, y in
                let down = down(Float(y) + 1)
                return (smooth(-0.10, 0.10, down - 0.5 + stroke(x, y) * 0.55 * sin(.pi * down)), 0)
            }
        case .mosaic:
            let stones = stones
            let gone = stones.middles.enumerated().map {
                isGone($1.y, $0 % stones.columns, $0 / stones.columns)
            }
            return { x, y in
                let (stone, edge) = stones.at(x, y)
                let joint = (1 - isStone(edge)) * smooth(0, 0.4, down(Float(y)))
                return (gone[stone] ? 1 : max(joint, smooth(0.94, 1, down(Float(y) + 1))), 0)
            }
        case .facets:
            // Large ones would look like teeth.
            let folds = folds(9)
            let gone = (0..<folds.count).map { isGone(folds.middle($0).y, $0, 0) }
            return { x, y in (gone[folds.at(x, y)] ? 1 : smooth(0.94, 1, down(Float(y) + 1)), 0) }
        case .knit:
            let stitches = stitches
            return { x, y in
                let stitch = stitches.at(x, y)
                let isGone = isGone((Float(stitch.row) + 0.2) * stitches.down, stitch.column, stitch.row)
                let gap = (1 - stitch.yarn) * 0.6 * smooth(0, 0.4, down(Float(y)))
                return (isGone ? 1 : max(gap, smooth(0.94, 1, down(Float(y) + 1))), 0)
            }
        case .grain, .print, .ribs, nil: return { _, _ in (0, 0) }
        default:
            let trace = trace()
            return { x, y in
                let down = down(Float(y) + 1)
                return (smooth(-0.07, 0.07, down - 0.5 + trace(x, y) * 1.5 * sin(.pi * down)), 0)
            }
        }
    }

    /// The picture of a band, whose lower edge is made of the texture.
    func framed(_ picture: Pixels) -> Pixels {
        guard case .band = place else { return picture }
        let from = max(0, height - Int(24 * scale))
        let (frayed, end) = (frayed(from: from), glow)
        let paper = SIMD3<Float>(250, 248, 244) * (isDark ? 0.62 : 1)
        return Pixels(width: width, height: height) { x, y in
            let colour = picture[x, y]
            guard y >= from else { return colour }
            let edge = frayed(x, y)
            return mix(mix(colour, paper, edge.torn), end, edge.cover)
        }
    }
}

func clamp(_ value: Float) -> Float { min(1, max(0, value)) }

func smooth(_ from: Float, _ to: Float, _ value: Float) -> Float {
    let share = clamp((value - from) / (to - from))
    return share * share * (3 - 2 * share)
}

func mix(_ one: Float, _ other: Float, _ share: Float) -> Float { one + (other - one) * share }

func mix(_ one: SIMD3<Float>, _ other: SIMD3<Float>, _ share: Float) -> SIMD3<Float> {
    one + (other - one) * share
}
