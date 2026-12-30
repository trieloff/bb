import Foundation

/// Patterns of pieces that lie on a ground: cut, set, sewn or thrown.
extension Brush {
    /// More of them where the colour is deep.
    func cutouts() -> Paint {
        let side = side(26, 15)
        return { x, y in
            var colour = tone(depth(x, y) * 0.40)
            let (column, row) = (Self.floor(x / side), Self.floor(y / side))
            for row in row - 1...row + 1 {
                for column in column - 1...column + 1 {
                    let middle = SIMD2(
                        Float(column) + 0.5 + (chance(column, row, 61) - 0.5) * 0.7,
                        Float(row) + 0.5 + (chance(column, row, 62) - 0.5) * 0.7) * side
                    let depth = depth(middle.x, middle.y)
                    guard chance(column, row, 63) < (isPart ? 0.85 : depth * 2.4 + 0.10) else { continue }
                    let angle = chance(column, row, 64) * 2 * .pi
                    let (sine, cosine) = (sin(angle), cos(angle))
                    let way = (SIMD2(x, y) - middle) / side
                    let (across, down) = (way.x * cosine + way.y * sine, way.y * cosine - way.x * sine)
                    let reach = 0.36 + 0.20 * chance(column, row, 65)
                    let far = across * across + down * down
                    let isInside =
                        switch Int(chance(column, row, 66) * 5) {
                        case 0: far < reach * reach
                        case 1: far < reach * reach * 1.7 && down > 0
                        case 2: down < reach * 0.8 && down > -reach + abs(across) * 2
                        // Seaweed.
                        case 3:
                            abs(across) < 0.62
                                && abs(down + 0.13 * sin(across * 9)) < 0.095 * (1 + 0.5 * abs(cos(across * 9)))
                        default: abs(across) < reach * 0.8 && abs(down) < reach * 0.55
                        }
                    guard isInside else { continue }
                    colour =
                        chance(column, row, 68) < 0.2
                        ? light : tone(0.22 + depth * 0.30 + 0.48 * chance(column, row, 67))
                }
            }
            return colour
        }
    }

    func stones() -> Paint {
        let side = side(17, 10)
        let line = 0.6 * point / side
        let pale = mix(tone(isDark ? 0.95 : 0.02), white, isDark ? 0.08 : 0.55)
        return { x, y in
            let (column, row) = (Self.floor(x / side), Self.floor(y / side))
            let (across, down) = (x / side - Float(column) - 0.5, y / side - Float(row) - 0.5)
            let depth = depth((Float(column) + 0.5) * side, (Float(row) + 0.5) * side)
            var board = tone(self.depth(x, y) * 0.45)
            if min(abs(across), abs(down)) < line { board = mix(board, tone(0.55), 0.28) }
            guard chance(column, row, 101) < (isPart ? max(0.45, depth * 1.4) : depth * 1.7 - 0.12)
            else { return board }
            func far(_ x: Float, _ y: Float) -> Float {
                ((across - x) * (across - x) + (down - y) * (down - y)).squareRoot()
            }
            let edge = far(0, 0)
            if edge > 0.47 { return board * (far(0.05, 0.08) < 0.47 ? 0.82 : 1) }
            let isPale = chance(column, row, 102) < 0.36
            let stone = isPale ? pale : tone(depth * 0.5 + 0.55) * (isDark ? 0.8 : 0.92)
            let shine = smooth(0.5, 0, far(-0.15, -0.17)) * (isPale && !isDark ? 0.4 : 0.26)
            return mix(stone * (1 - 0.16 * smooth(0.25, 0.47, edge)), white, shine)
        }
    }

    func punched() -> Paint {
        let (across, down) = (side(8.5, 5.2), side(16, 10))
        return { x, y in
            let (column, row) = (Self.floor(x / across), Self.floor(y / down))
            let place = SIMD2(x / across - Float(column) - 0.5, y / down - Float(row) - 0.5)
            let depth = depth((Float(column) + 0.5) * across, (Float(row) + 0.5) * down)
            guard abs(place.x) < 0.27, abs(place.y) < 0.35 else {
                let fibre = chance(Self.floor(x / point / 2), Self.floor(y / point / 2), 111) - 0.5
                return tone(depth * 0.42 + 0.03 * Float((row / 4) & 1) + fibre * 0.02)
            }
            guard chance(column, row, 112) < depth * 1.15 - 0.02 else { return tone(depth * 0.42 + 0.09) }
            // The card's own thickness.
            return tone(depth * 0.42 + 0.50) * (place.y < -0.29 ? 0.86 : 1)
        }
    }

    /// All on one tilt, over an empty ground.
    func bars() -> Paint {
        let side = side(29, 15)
        let (cosine, sine) = (cos(Float(-0.42)), sin(Float(-0.42)))
        return { left, top in
            var colour = tone(depth(left, top) * 0.50)
            let (x, y) = ((left * cosine - top * sine) / side, (left * sine + top * cosine) / side)
            let (column, row) = (Self.floor(x), Self.floor(y))
            for row in row - 2...row + 2 {
                for column in column - 2...column + 2 {
                    let middle = SIMD2(
                        Float(column) + 0.5 + 0.5 * (chance(column, row, 231) - 0.5),
                        Float(row) + 0.5 + 0.6 * (chance(column, row, 232) - 0.5))
                    let (across, down) = (abs(x - middle.x), abs(y - middle.y))
                    guard across < 1.4, down < 0.5 else { continue }
                    let depth = depth(
                        (middle.x * cosine + middle.y * sine) * side, (middle.y * cosine - middle.x * sine) * side)
                    guard
                        chance(column, row, 233) < (isPart ? 0.5 : depth * 1.2 + (isSmall ? 0.22 : 0.10))
                    else { continue }
                    let isInside =
                        switch chance(column, row, 234) {
                        case ..<0.40:
                            across < 0.5 + 0.9 * chance(column, row, 235)
                                && down < 0.05 + 0.08 * chance(column, row, 236)
                        case ..<0.62: across < 0.36 && down < 0.27
                        case ..<0.75: across * across + down * down < 0.09
                        case ..<0.88: down < 0.5 && across < 0.075
                        default: across < 0.42 && down < 0.09 || down < 0.42 && across < 0.09
                        }
                    guard isInside else { continue }
                    colour =
                        chance(column, row, 237) < 0.16 ? light : tone(0.34 + 0.62 * chance(column, row, 238))
                }
            }
            return colour
        }
    }

    /// Also of the neighbouring colours, and a few of the one across.
    func points() -> Paint {
        let side = side(4.6, 3.3)
        let others = [(0.16, -45.0), (0.30, 40), (0.38, 180)].map { (Float($0), tones(turnedBy: $1)) }
        return { x, y in
            var colour = tone(depth(x, y) * 0.55)
            let (column, row) = (Self.floor(x / side), Self.floor(y / side))
            for row in row - 1...row + 1 {
                for column in column - 1...column + 1 {
                    let middle = SIMD2(
                        Float(column) + 0.5 + 0.8 * (chance(column, row, 291) - 0.5),
                        Float(row) + 0.5 + 0.8 * (chance(column, row, 292) - 0.5)) * side
                    let way = SIMD2(x, y) - middle
                    let reach = (0.38 + 0.18 * chance(column, row, 293)) * side
                    guard (way * way).sum() < reach * reach else { continue }
                    let deep = depth(middle.x, middle.y) * 0.85 + 0.34 * (chance(column, row, 294) - 0.45)
                    let kind = chance(column, row, 295)
                    colour = others.first { kind < $0.0 }?.1(deep) ?? tone(deep)
                }
            }
            return colour
        }
    }

    /// More and larger ones where the colour is deep.
    func terrazzo() -> Paint {
        let whole = side(17, 9.5)
        let kinds: [(side: Float, seed: UInt32)] = [(whole * 0.55, 310), (whole, 330)]
        return { x, y in
            let sand = chance(Self.floor(x / point), Self.floor(y / point), 301) - 0.5
            var colour = tone(depth(x, y) * 0.42 + 0.03 + 0.03 * sand)
            for (side, seed) in kinds {
                let (column, row) = (Self.floor(x / side), Self.floor(y / side))
                for row in row - 1...row + 1 {
                    for column in column - 1...column + 1 {
                        let middle = SIMD2(
                            Float(column) + 0.5 + 0.55 * (chance(column, row, seed) - 0.5),
                            Float(row) + 0.5 + 0.55 * (chance(column, row, seed + 1) - 0.5))
                        let way = SIMD2(x, y) / side - middle
                        guard (way * way).sum() < 0.36 else { continue }
                        let depth = depth(middle.x * side, middle.y * side)
                        guard chance(column, row, seed + 2) < (isPart ? 0.7 : depth + 0.16) else { continue }
                        // Five straight cuts.
                        let turn = chance(column, row, seed + 3) * 2 * .pi
                        let isInside = (0..<5).allSatisfy { edge in
                            let piece = column * 5 + edge
                            let angle =
                                turn + Float(edge) * 0.4 * .pi + 0.7 * (chance(piece, row, seed + 4) - 0.5)
                            return way.x * cos(angle) + way.y * sin(angle)
                                <= 0.17 + 0.24 * chance(piece, row, seed + 5)
                        }
                        guard isInside else { continue }
                        let kind = chance(column, row, seed + 6)
                        colour = kind < 0.24 ? light : tone(0.26 + 0.70 * kind)
                    }
                }
            }
            return colour
        }
    }

    /// The deeper the colour, the less order.
    func rubble() -> Paint {
        let side = side(16, 9)
        return { x, y in
            var colour = tone(depth(x, y) * 0.42)
            let (column, row) = (Self.floor(x / side), Self.floor(y / side))
            for row in row - 1...row + 1 {
                for column in column - 1...column + 1 {
                    let place = SIMD2(Float(column) + 0.5, Float(row) + 0.5)
                    let depth = depth(place.x * side, place.y * side)
                    let loose = depth * depth * 0.9
                    let moved = SIMD2(chance(column, row, 341), chance(column, row, 342)) - 0.5
                    let way = SIMD2(x, y) / side - place - moved * loose
                    let angle = loose * (chance(column, row, 343) - 0.5) * 3
                    let (sine, cosine) = (sin(angle), cos(angle))
                    let edge = max(abs(way.x * cosine + way.y * sine), abs(way.y * cosine - way.x * sine))
                    guard edge < 0.44 else { continue }
                    colour =
                        edge > 0.36
                        ? tone(depth * 0.42 + 0.52)
                        : mix(colour, tone(depth * 0.62 + 0.14 + 0.22 * chance(column, row, 344) * depth), 0.72)
                }
            }
            return colour
        }
    }
}
