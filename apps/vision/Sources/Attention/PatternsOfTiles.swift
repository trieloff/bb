import Foundation

/// Patterns that cover everything: tiles, cloth, wood and stone.
extension Brush {
    func quarters() -> Paint {
        let side = side(22, 12)
        return { x, y in
            let (column, row) = (Self.floor(x / side), Self.floor(y / side))
            let depth = depth((Float(column) + 0.5) * side, (Float(row) + 0.5) * side)
            var place = SIMD2(x / side - Float(column), y / side - Float(row))
            let way = Int(chance(column, row, 71) * 4)
            if way & 1 == 1 { place.x = 1 - place.x }
            if way & 2 == 2 { place.y = 1 - place.y }
            let far = (place * place).sum().squareRoot()
            if far < 0.42 { return tone(depth * 0.9 - 0.12) }
            if far > 0.985 { return tone(depth * 0.9 - 0.10) }
            let more = 0.20 + 0.14 * chance(column, row, 72)
            return tone(depth * 0.9 + more * smooth(0, 0.3, depth + 0.12))
        }
    }

    func scales() -> Paint {
        let (across, down) = (side(15, 9), side(21, 13))
        return { x, y in
            let (one, other) = (x / across + y / down, x / across - y / down)
            let (column, row) = (Self.floor(one), Self.floor(other))
            let place = SIMD2(one - Float(column), other - Float(row))
            let depth = depth(Float(column + row + 1) / 2 * across, Float(column - row) / 2 * down)
            // Every fifth makes a larger diamond, with a dark heart.
            let (left, right) = (Self.rest(column, 5), Self.rest(row, 5))
            let isRing = left == 0 || right == 0
            let isHeart = (2...3).contains(left) && (2...3).contains(right)
            let edge = min(place.x, 1 - place.x, place.y, 1 - place.y)
            let more: Float = isRing ? 0.24 : isHeart ? -0.16 : 0
            return tone(
                depth * 0.86 + more * smooth(-0.1, 0.35, depth) + 0.02 + (place.x - place.y) * 0.09
                    - (edge < 0.07 ? 0.16 : 0))
        }
    }

    func boxes() -> Paint {
        struct Box {
            let from, size: SIMD2<Float>
            let level, id: Int
            /// The next one that isn't in it.
            var next = 0
        }
        let (least, room, round) = (side(24, 13), side(3, 1.6), side(4, 2))
        var boxes: [Box] = []
        func split(_ box: Box) {
            let place = boxes.count
            boxes.append(box)
            defer { boxes[place].next = boxes.count }
            let isWide = box.size.x > box.size.y * 1.05
            guard box.level < 6, max(box.size.x, box.size.y) > least * 1.9 else { return }
            let share = 0.30 + 0.40 * chance(box.id, box.level + seed % 97, 131)
            let inner = box.size - 2 * room
            let along = (isWide ? inner.x : inner.y) - room
            var from = box.from + room
            for (index, share) in [share, 1 - share].enumerated() {
                let size = isWide ? SIMD2(along * share, inner.y) : SIMD2(inner.x, along * share)
                split(Box(from: from, size: size, level: box.level + 1, id: box.id * 2 + 1 + index))
                if isWide { from.x += size.x + room } else { from.y += size.y + room }
            }
        }
        let over = 4 * point
        split(Box(from: shift - over, size: size + 2 * over, level: 0, id: 0))
        let all = boxes
        let depths = all.map { depth($0.from.x + $0.size.x / 2, $0.from.y + $0.size.y / 2) }
        return { x, y in
            // The last one is the innermost.
            var (inner, index) = (0, 0)
            while index < all.count {
                let box = all[index]
                let place = SIMD2(x, y) - box.from
                let edge = pointwiseMin(place, box.size - place)
                guard edge.min() >= 0 else {
                    index = box.next
                    continue
                }
                let corner = pointwiseMax(round - edge, .zero)
                if (corner * corner).sum() <= round * round { inner = index }
                index += 1
            }
            // There are too few for the outline to be told by them alone.
            let depth = mix(depths[inner], self.depth(x, y), 0.6)
            let more: Float = all[inner].level.isMultiple(of: 2) ? 0.16 : -0.07
            return tone(
                depth * 0.88 + more * smooth(-0.15, 0.3, depth)
                    + 0.10 * (chance(all[inner].id, 3 + seed % 97, 132) - 0.5))
        }
    }

    /// Seen from a corner, in a grid of hexagons.
    func cubes() -> Paint {
        let side = side(14, 8.5)
        let half = side * 0.866
        return { x, y in
            let near = Int((y / (1.5 * side)).rounded())
            var (closest, way, piece) = (Float.infinity, SIMD2<Float>.zero, SIMD2<Int>.zero)
            for row in near - 1...near + 1 {
                let start: Float = row.isMultiple(of: 2) ? 0 : 0.5
                let column = Int((x / (2 * half) - start).rounded())
                let there = SIMD2(x - (Float(column) + start) * 2 * half, y - Float(row) * 1.5 * side)
                let far = (there * there).sum()
                if far < closest { (closest, way, piece) = (far, there, SIMD2(column, row)) }
            }
            let depth = depth(x - way.x, y - way.y) * 0.84 + 0.06 + 0.10 * (chance(piece.x, piece.y, 141) - 0.5)
            let more = smooth(-0.2, 0.3, depth)
            if way.y < -abs(way.x) * 0.577 { return tone(depth - 0.15 * more) }
            return tone(depth + (way.x < 0 ? 0.06 : 0.24) * more)
        }
    }

    /// Where two stripes meet, they mix.
    func tartan() -> Paint {
        let side = side(54, 27)
        @Sendable func stripe(_ place: Float) -> Float {
            switch place - place.rounded(.down) {
            case ..<0.36: 1
            case ..<0.42: 0.1
            case ..<0.48: 0.8
            case 0.72..<0.755: -0.5
            default: 0
            }
        }
        return { x, y in
            let depth = depth(x, y)
            let isOver = Self.rest(Self.floor((x + y) / (1.5 * point)), 2) == 0
            let (across, down) = (stripe(x / side + 0.1), stripe(y / side + 0.2))
            let thread = mix(across, down, isOver ? 0.38 : 0.62)
            return tone(depth * 0.70 + 0.04 + 0.34 * thread * (0.55 + 0.45 * depth))
        }
    }

    /// Some are in the neighbouring colours.
    func squares() -> Paint {
        let side = side(21, 11)
        let others = [-34.0, 26, 48].map(tones)
        let joint = tone(isDark ? 0 : 0.75)
        return { x, y in
            let place = SIMD2(x / side + 0.12 * sin(y / side * 1.1 + 1), y / side + 0.12 * sin(x / side * 0.9))
            let (column, row) = (Self.floor(place.x), Self.floor(place.y))
            let depth = depth((Float(column) + 0.5) * side, (Float(row) + 0.5) * side)
            let deep = depth * 0.72 + 0.42 * (chance(column, row, 221) - 0.36)
            let kind = Int(chance(column, row, 222) * 7)
            let colour = kind < others.count ? others[kind](deep) : tone(deep)
            let inside = SIMD2(place.x - Float(column), place.y - Float(row))
            let edge = min(inside.min(), 1 - inside.max())
            let canvas = (TextureArt.waves(x / point / 2, y / point / 2, 224) - 0.5) * 9
            return mix(joint, colour, 0.62 + 0.38 * smooth(0, 0.07, edge)) + canvas
        }
    }

    /// Circles around the crossings overlap to seeds.
    func seeds() -> Paint {
        let side = side(25, 14)
        return { x, y in
            let place = SIMD2(
                x / side - (x / side).rounded(.down) - 0.5, y / side - (y / side).rounded(.down) - 0.5)
            let (across, down) = (abs(place.x), abs(place.y))
            let (along, aside) = down > across ? (across, 0.5 - down) : (down, 0.5 - across)
            let depth = depth(x, y)
            let edge = 0.215 * (1 - pow(along / 0.46, 2.2)) - aside
            if along < 0.46, edge > 0 {
                guard edge > 0.075, along < 0.36 else { return mix(tone(depth * 0.72), light, 0.45) }
                return aside < 0.022 && along < 0.24 ? tone(depth * 0.6 + 0.02) : tone(depth * 0.72 + 0.30)
            }
            let far = (place * place).sum().squareRoot()
            let isCross = abs(across - down) < 0.028 && far < 0.17 && far > 0.09
            return far < 0.055 || isCross ? mix(tone(depth * 0.72), light, 0.6) : tone(depth * 0.80 + 0.03)
        }
    }

    func garnets() -> Paint {
        let side = side(19, 11)
        let wall: Float = isSmall ? 0.062 : 0.042
        let gold = mix(gold, tone(0.2), 0.1)
        // The walls go in steps rather than straight.
        let steps: [Float] = [0, 0.13, 0.26, 0.13, 0]
        return { x, y in
            let row = Self.floor(y / side)
            let down = y / side - Float(row)
            let step = min(4, max(0, Self.floor(down * 5)))
            let way: Float = row.isMultiple(of: 2) ? 1 : -1
            let left = x / side - steps[step] * way
            let column = Self.floor(left)
            let across = left - Float(column)
            var edge = min(across, 1 - across, down, 1 - down)
            // Where one step goes over into the next.
            let near = across > 0.5 ? across - 1 : across
            for (next, far) in [(step - 1, down * 5 - Float(step)), (step + 1, Float(step + 1) - down * 5)]
            where steps.indices.contains(next) {
                let jump = (steps[next] - steps[step]) * way
                if near > min(0, jump) - wall, near < max(0, jump) + wall { edge = min(edge, far / 5) }
            }
            if edge < wall { return gold }
            let depth = depth((Float(column) + 0.5) * side, (Float(row) + 0.5) * side)
            // Foil with a fine grid shines through the stone.
            let grid = Self.floor(x / (1.6 * point)) + Self.floor(y / (1.6 * point))
            let foil: Float = grid.isMultiple(of: 2) ? 0.05 : 0
            let far = ((across - 0.3) * (across - 0.3) + (down - 0.25) * (down - 0.25)).squareRoot()
            return mix(
                tone(depth * 0.80 + 0.12 + 0.26 * (chance(column, row, 242) - 0.4) + foil), white,
                0.22 * smooth(0.45, 0, far))
        }
    }

    func logCabin() -> Paint {
        let side = side(46, 26)
        let rings: Float = isSmall ? 3.5 : 4.5
        return { x, y in
            let (column, row) = (Self.floor(x / side), Self.floor(y / side))
            var place = SIMD2(x / side - Float(column) - 0.5, y / side - Float(row) - 0.5)
            if !column.isMultiple(of: 2) { place.x *= -1 }
            if !row.isMultiple(of: 2) { place.y *= -1 }
            let far = max(abs(place.x), abs(place.y)) * 2 * rings - 0.5
            guard far >= 0 else { return tone(0.98) }
            let ring = Self.floor(far)
            let isLight = place.x + place.y < 0
            let strip = (abs(place.x) > abs(place.y) ? 1 : 2) + row * 5 + (isLight ? 9 : 0)
            let depth = depth(x, y)
            let deep = isLight ? depth * 0.42 : depth * 0.55 + 0.34
            let seam = far - Float(ring)
            return tone(deep + 0.13 * (chance(ring + column * 7, strip, 251) - 0.5))
                * (seam < 0.10 || seam > 0.94 ? 0.93 : 1)
        }
    }

    func stars() -> Paint {
        let side = side(31, 17)
        return { x, y in
            let (column, row) = (Self.floor(x / side), Self.floor(y / side))
            let (across, down) = (abs(x / side - Float(column) - 0.5), abs(y / side - Float(row) - 0.5))
            // Two squares, one of them on its corner.
            let star = min(max(across, down) / 0.354, (across + down) / 0.5)
            switch star {
            case 0.945..<1.055, 0.42..<0.52: return light
            case ..<1:
                let depth = depth((Float(column) + 0.5) * side, (Float(row) + 0.5) * side)
                return star < 0.42
                    ? tone(depth * 0.55 + 0.02)
                    : tone(depth * 0.72 + 0.24 + 0.10 * (chance(column, row, 271) - 0.5))
            default:
                let (column, row) = (Int((x / side).rounded()), Int((y / side).rounded()))
                let depth = depth(Float(column) * side, Float(row) * side)
                return tone(depth * 0.66 + 0.06 + 0.14 * (chance(column, row, 272) - 0.3))
            }
        }
    }

    /// Triangles, each cut in three from its middle.
    func marquetry() -> Paint {
        let side = side(27, 15)
        let tall = side * 0.866
        let tones: [Float] = [0.02, 0.26, 0.40, 0.33, 0.10, 0.20]
        return { x, y in
            let place = SIMD2(x / side, y / tall)
            let row = Self.floor(place.y)
            let down = place.y - Float(row)
            let start: Float = row.isMultiple(of: 2) ? 0 : 0.5
            let across = place.x - start - down * 0.5
            let column = Self.floor(across)
            let isUp = across - Float(column) > 1 - down
            let corner = SIMD2(Float(column) + start, Float(row))
            let corners: [SIMD2<Float>] =
                isUp
                ? [corner + [1, 0], corner + [1.5, 1], corner + [0.5, 1]]
                : [corner, corner + [1, 0], corner + [0.5, 1]]
            let middle = (corners[0] + corners[1] + corners[2]) / 3
            let far = corners.map { corner in
                let way = (place - corner) * SIMD2(1, 0.866)
                return (way * way).sum().squareRoot()
            }
            let piece = far[0] >= max(far[1], far[2]) ? 0 : far[1] >= far[2] ? 1 : 2
            let next = max(far[(piece + 1) % 3], far[(piece + 2) % 3])
            let kind = (isUp ? 3 : 0) + piece
            let depth = depth(middle.x * side, middle.y * tall)
            // The grain runs along each piece.
            let angle = Float(kind) * .pi / 3
            let (sine, cosine) = (sin(angle), cos(angle))
            let grain = TextureArt.waves(
                (x * cosine + y * sine) / (1.1 * point), (y * cosine - x * sine) / (14 * point), 321)
            return tone(depth * 0.70 + 0.02 + tones[kind] * (0.5 + 0.5 * depth) + 0.05 * (grain - 0.5))
                * (far[piece] - next < 0.028 ? 0.88 : 1)
        }
    }

    /// A grid as through a ball of glass.
    func bulge() -> Paint {
        let side = side(12, 7)
        let reach = size.min() * (isSmall ? 0.36 : 0.44)
        let middle = shift + size * SIMD2(0.40 + 0.05 * Float(seed % 7), 0.56)
        return { x, y in
            let way = SIMD2(x, y) - middle
            let far = (way * way).sum().squareRoot() / reach
            let nearer = far < 1 ? asin(far) / max(0.001, far) * 0.45 + 0.293 * far * far : 1
            let place = (middle + way * nearer) / side
            let (column, row) = (Self.floor(place.x), Self.floor(place.y))
            let inside = place - SIMD2(Float(column), Float(row))
            let depth = depth(x, y)
            if min(inside.min(), 1 - inside.max()) < 0.07 { return tone(depth * 0.45 + 0.02) }
            let ball = far < 1 ? 0.22 * (1 - far * far) : 0
            return tone(depth * 0.60 + ((column + row).isMultiple(of: 2) ? 0.30 + ball : 0.04 - ball * 0.3))
        }
    }
}
