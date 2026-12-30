import Foundation

/// Patterns that flow, grow in rows or go round.
extension Brush {
    func feathers() -> Paint {
        let (across, down) = (side(26, 15), side(21, 13))
        return { x, y in
            let near = Self.floor(y / down)
            for row in near - 2...near + 1 {
                let start: Float = row.isMultiple(of: 2) ? 0 : 0.5
                let column = Int((x / across - start).rounded())
                let middle = (Float(column) + start) * across
                let (aside, along) = ((x - middle) / (across * 0.5), y / down - Float(row))
                // The tip is at the lower end.
                let half = 1.06 * max(0, 1 - pow(max(0, along - 0.7) / 1.5, 1.6)).squareRoot()
                guard along < 2.2, abs(aside) < half * (1 - 0.42 * smooth(1.1, 2.2, along)) else { continue }
                let depth = depth(middle, (Float(row) + 1.3) * down)
                let vane = 0.05 * sin((along * 2.4 - abs(aside) * 1.5) * 9)
                let shaft: Float = abs(aside) < 0.07 ? (aside > 0 ? -0.12 : -0.072) : 0
                return tone(
                    depth * 0.86 + 0.16 * (along - 1) * smooth(0, 0.3, depth + 0.1) + vane + shaft + 0.05
                        + 0.08 * (chance(column, row, 81) - 0.5))
            }
            return tone(depth(x, y))
        }
    }

    /// Blotches with sharp edges and pits.
    func rust() -> Paint {
        let side = side(34, 15)
        let rusty = tones(turnedBy: 180)
        return { x, y in
            let depth = depth(x, y)
            let blotch = TextureArt.ragged(x / side, y / side, 91)
            let cloud = TextureArt.ragged(x / side * 2.7 + 9, y / side * 2.7, 95)
            let pit = chance(Self.floor(x / point), Self.floor(y / point), 99)
            let edge = blotch + depth * 0.36 - 0.72
            let iron = tone(depth * 0.9 + (cloud - 0.5) * 0.30 + (pit - 0.5) * 0.06)
            guard edge > 0 else { return iron }
            let deep = depth * 0.55 + cloud * 0.75 - 0.10 + (pit > 0.93 ? 0.25 : 0) - 0.25 * exp(-edge * 40)
            return mix(iron, rusty(isDark ? 0.26 + 0.5 * clamp(deep) : 0.36 + 0.64 * clamp(deep)), smooth(0, 0.03, edge))
        }
    }

    func scallops() -> Paint {
        let reach = side(19, 11)
        return { x, y in
            let near = Self.floor(y / (reach * 0.5))
            for row in stride(from: near + 2, through: near, by: -1) {
                let start: Float = row.isMultiple(of: 2) ? 0 : 1
                let middle = SIMD2(((x / reach - start) / 2).rounded() * 2 + start, Float(row) * 0.5) * reach
                let way = SIMD2(x, y) - middle
                let far = (way * way).sum().squareRoot() / reach
                guard far < 1, way.y <= 0 else { continue }
                let depth = depth(middle.x, middle.y - reach * 0.4)
                let ring: Float = Int(far * 4).isMultiple(of: 2) ? -0.05 : 0.19
                return tone(depth * 0.84 + ring * smooth(-0.15, 0.3, depth) + 0.04)
            }
            return tone(depth(x, y))
        }
    }

    func marbled() -> Paint {
        let side = side(42, 20)
        let tones: [Float] = [-0.20, 0.10, -0.06, 0.26, 0.02]
        return { left, top in
            let depth = depth(left, top)
            let (x, y) = (left / side, top / side)
            let bend = (sin(x * 1.9 + 1.3 * sin(y * 1.4 + 0.6)) + 0.6 * sin(x * 3.7 - y * 1.1 + 2)) * 0.55
            let drift = TextureArt.waves(x * 0.9 + bend * 0.5, y * 0.9 + 5, 122) * 2.4
            let comb = sin((x + 0.12 * drift) * 7.5) * 0.30
            let paint = (y * 1.7 + bend + drift * 0.9 + comb) * 2.1
            let band = Self.floor(paint)
            let vein: Float = paint - Float(band) < 0.10 ? -0.24 : 0
            return tone(
                depth * 0.80 + 0.09 + (tones[Self.rest(band, 5)] + vein) * (0.45 + 0.55 * smooth(0, 0.3, depth)))
        }
    }

    /// Pieces around the points of a shaken grid, whose cells are 1 wide.
    private struct Plates {
        let left, top, columns, rows: Int
        /// The middle of each, and a number from 0 to 1 that's its own.
        let middles: [SIMD3<Float>]

        init(from: SIMD2<Float>, to: SIMD2<Float>, _ seed: UInt32, _ brush: Brush) {
            (left, top) = (Brush.floor(from.x) - 1, Brush.floor(from.y) - 1)
            (columns, rows) = (Brush.floor(to.x) + 2 - left, Brush.floor(to.y) + 2 - top)
            middles = (0..<columns * rows).map { [left, top, columns] index in
                let (column, row) = (left + index % columns, top + index / columns)
                return SIMD3(
                    Float(column) + 0.1 + 0.8 * brush.chance(column, row, seed),
                    Float(row) + 0.1 + 0.8 * brush.chance(column, row, seed + 1),
                    brush.chance(column, row, seed + 2))
            }
        }

        /// How far it is to the next crack, and the number of the piece.
        func at(_ place: SIMD2<Float>) -> (edge: Float, own: Float) {
            let column = min(columns - 2, max(1, Brush.floor(place.x) - left))
            let row = min(rows - 2, max(1, Brush.floor(place.y) - top))
            var (first, second) = (Float.infinity, Float.infinity)
            var (own, other) = (SIMD3<Float>.zero, SIMD3<Float>.zero)
            for row in row - 1...row + 1 {
                for index in row * columns + column - 1...row * columns + column + 1 {
                    let middle = middles[index]
                    let (across, down) = (middle.x - place.x, middle.y - place.y)
                    let far = across * across + down * down
                    if far < first {
                        (second, other) = (first, own)
                        (first, own) = (far, middle)
                    } else if far < second {
                        (second, other) = (far, middle)
                    }
                }
            }
            let (across, down) = (own.x - other.x, own.y - other.y)
            return ((second - first) / (2 * (across * across + down * down).squareRoot()), own.z)
        }
    }

    /// Plates between cracks, and finer cracks within them.
    func craquelure() -> Paint {
        let side = side(34, 17)
        let fine: Float = 2.6
        let plates = Plates(from: shift / side - 1, to: (shift + size) / side + 1, 210, self)
        let splinters = Plates(from: (shift / side - 1) * fine, to: ((shift + size) / side + 1) * fine, 214, self)
        @Sendable func bend(_ place: SIMD2<Float>, _ seed: UInt32) -> Float {
            TextureArt.waves(place.x * 1.5, place.y * 1.5, seed) * 0.6
                + TextureArt.waves(place.x * 4.5, place.y * 4.5, seed + 1) * 0.4 - 0.5
        }
        return { left, top in
            let place = SIMD2(left, top) / side
            let bend = SIMD2(bend(place, 201), bend(place, 205))
            let (edge, own) = plates.at(place + bend * 0.7)
            let next = splinters.at((place + bend * 0.7) * fine).edge
            let depth = depth(left, top)
            let varnish = tone(
                depth * 0.86 + 0.08 * (own - 0.5) + 0.05 + 0.10 * smooth(0.25, 0, edge))
            let crack = tone(isDark ? 0 : depth * 0.5 + 0.62)
            let cracked = mix(
                mix(varnish, crack, 0.45 * (1 - smooth(0.02, 0.06, next))), crack,
                0.95 * (1 - smooth(0.018, 0.045, edge)))
            return mix(cracked, light, 0.35 * smooth(0.045, 0.07, edge) * smooth(0.13, 0.07, edge))
        }
    }

    func flames() -> Paint {
        let (across, down) = (side(5, 3.4), side(6, 3.6))
        let step: Float = isSmall ? 0.8 : 1
        let tones: [Float] = [-0.16, 0.02, 0.20, 0.34, 0.12]
        return { x, y in
            let column = Self.floor(x / across)
            let place = Float(Self.rest(column, 14))
            // One tall flame, one low one.
            let rise = min(place, 14 - place) * (Self.rest(column, 28) < 14 ? 1 : 0.62) * step
            let band = Self.floor((y / down + rise) / 2)
            let depth = depth((Float(column) + 0.5) * across, (Float(band) * 2 + 1 - rise) * down)
            let aside = abs(x / across - Float(column) - 0.5) * 2
            return tone(depth * 0.74 + 0.08 + tones[Self.rest(band, 5)] * (0.6 + 0.4 * depth))
                * (1 - 0.13 * aside * aside)
        }
    }

    func waves() -> Paint {
        let (across, down, stone) = (side(58, 30), side(27, 15), side(3.3, 2.2))
        return { x, y in
            let (column, row) = (Self.floor(x / stone), Self.floor(y / stone))
            // The stones follow the wave only as well as stones do.
            let bent = x + (TextureArt.waves(x / stone, y / stone, 263) - 0.5) * stone * 0.8
            let place = y / down + 0.42 * sin(bent / across * 2 * .pi)
            let part = place - place.rounded(.down)
            let isBorder = min(part, abs(part - 0.5), 1 - part) * down < 0.5 * point
            let depth = depth((Float(column) + 0.5) * stone, (Float(row) + 0.5) * stone)
            let joint = max(
                abs(x / stone - Float(column) - 0.5 + 0.3 * (chance(column, row, 264) - 0.5)),
                abs(y / stone - Float(row) - 0.5 + 0.3 * (chance(column, row, 265) - 0.5)))
            let colour =
                part < 0.5
                ? tone(depth * 0.60 + 0.36 + 0.14 * (chance(column, row, 261) - 0.5))
                : mix(tone(depth * 0.30 + 0.07 * chance(column, row, 262)), light, isDark ? 0.12 : 0.35)
            return joint > 0.42 || isBorder ? colour * 0.94 : colour
        }
    }

    func flowers() -> Paint {
        let side = side(25, 14)
        return { x, y in
            let near = Self.floor(y / (side * 0.87))
            var (far, way, piece) = (Float.infinity, SIMD2<Float>.zero, (0, 0))
            for row in near - 1...near + 1 {
                let start: Float = row.isMultiple(of: 2) ? 0 : 0.5
                let left = Self.floor(x / side - start)
                for column in left - 1...left + 1 {
                    let shake = SIMD2(chance(column, row, 281), chance(column, row, 282)) - 0.5
                    let there =
                        SIMD2(x, y) / side
                        - SIMD2(Float(column) + start + 0.5, (Float(row) + 0.5) * 0.87) - 0.12 * shake
                    let length = (there * there).sum().squareRoot()
                    if length < far { (far, way, piece) = (length, there, (column, row)) }
                }
            }
            let depth = depth(x - way.x * side, y - way.y * side)
            guard far < 0.48 else { return tone(depth * 0.72 + 0.26) }
            if far < 0.085 { return tone(depth * 0.4 + 0.58) }
            if far < 0.15 { return light }
            let (column, row) = piece
            let petals = Float(5 + Int(chance(column, row, 283) * 4))
            let petal = 0.31 + 0.075 * cos(atan2(way.y, way.x) * petals + chance(column, row, 284) * 6)
            if far < petal - 0.05 { return tone(depth * 0.55 + 0.20 + 0.38 * chance(column, row, 285)) }
            if far < petal { return mix(tone(depth * 0.72 + 0.10), light, 0.8) }
            return tone(depth * 0.72 + 0.10 + 0.10 * chance(column, row, 286))
        }
    }

    /// Each quarter has tones of its own, and smaller discs lie between them.
    func discs() -> Paint {
        let side = side(50, 27)
        return { x, y in
            var piece = SIMD2(Self.floor(x / side), Self.floor(y / side))
            var way = SIMD2(x / side - Float(piece.x) - 0.5, y / side - Float(piece.y) - 0.5)
            var far = (way * way).sum().squareRoot()
            var (reach, rings): (Float, Float) = (0.5, 5)
            if far > reach {
                piece = SIMD2(Int((x / side).rounded()), Int((y / side).rounded()))
                way = SIMD2(x / side - Float(piece.x), y / side - Float(piece.y))
                far = (way * way).sum().squareRoot()
                (reach, rings) = (0.205, 2.5)
                piece.x += 100
                guard far < reach else { return tone(depth(x, y) * 0.62) }
            }
            let depth = depth(x - way.x * side, y - way.y * side)
            let quarter = (way.x > 0 ? 1 : 0) + (way.y > 0 ? 2 : 0)
            let ring = Self.floor(far / reach * rings)
            let kind = chance(piece.x * 4 + quarter, piece.y * 8 + ring, 331)
            if kind < 0.13 { return light }
            return tone(depth * 0.62 + 0.62 * (kind - 0.22) + (ring.isMultiple(of: 2) ? -0.06 : 0.06))
        }
    }

    /// With a flower in each.
    func pearls() -> Paint {
        let side = side(48, 27)
        let count: Float = isSmall ? 14 : 20
        let pearl: Float = isSmall ? 0.062 : 0.046
        return { x, y in
            let way = SIMD2(
                x / side - (x / side).rounded(.down) - 0.5, y / side - (y / side).rounded(.down) - 0.5)
            let far = (way * way).sum().squareRoot()
            let angle = atan2(way.y, way.x)
            let depth = depth(x, y)
            switch far {
            case ..<0.055: return light
            case ..<0.345:
                let petal = 0.17 + 0.075 * abs(cos(angle * 4))
                return tone(depth * 0.61 + (far < petal * 0.62 ? 0.12 : far < petal ? 0.34 : 0.04))
            case ..<0.475:
                let next = (angle / (2 * .pi) * count).rounded() / count * 2 * .pi
                let there = way - SIMD2(cos(next), sin(next)) * 0.41
                return (there * there).sum().squareRoot() < pearl ? light : tone(depth * 0.62 + 0.32)
            default:
                let corner = SIMD2(0.5 - abs(way.x), 0.5 - abs(way.y))
                let length = (corner * corner).sum().squareRoot()
                return length < 0.045 ? light : tone(length < 0.13 ? depth * 0.62 + 0.30 : depth * 0.70 + 0.12)
            }
        }
    }
}
