/// How the tiles of Work fill their rows. However many there are, no row has a gap.
enum WallPlan {
    /// What a list has room for.
    struct Room: Equatable, Sendable {
        var columns = 2
        /// Whether three small ones are legible beside each other.
        var hasThirds = true
        /// How many snoozed ones are beside each other.
        var small = 4
        /// How many pinned ones are beside each other.
        var pins = 3
        /// How much higher the tiles are for larger text.
        var scale = 1.0

        init(columns: Int = 2, hasThirds: Bool = true) {
            self.columns = columns
            self.hasThirds = hasThirds
        }

        /// - Parameters:
        ///   - width: the list's, or 0 while that isn't known.
        ///   - scale: how large the person has their text.
        init(width: Double, scale: Double, isSingle: Bool) {
            columns = isSingle ? 1 : max(2, Int(width / (280 * max(1, scale))))
            hasThirds = !isSingle && scale < 1.2 && (width == 0 || width >= 370)
            small = isSingle ? 2 : max(2, Int((width == 0 ? 393 : width) / (92 * max(1, scale))))
            self.scale = min(1.6, max(1, scale))
            pins = isSingle ? 1 : hasThirds ? max(3, Int((width - 24) / (122 * max(1, scale)))) : 2
        }
    }

    enum Shape: Equatable, Sendable {
        /// Across, with what it says.
        case lead
        /// The same, but low.
        case strip
        /// Beside each other, as wide and as high.
        case row
        /// Two columns of a high one and a low one, which end level.
        case block
        /// The same as a row, but low.
        case pins
    }

    struct Row: Equatable, Sendable {
        let shape: Shape
        let tiles: Range<Int>
    }

    /// The first across, and then two columns.
    static func unread(_ count: Int, in room: Room) -> [Row] {
        guard count > 0 else { return [] }
        guard room.columns == 2 else {
            return rows(counts(count, columns: room.columns), room.columns == 1 ? .lead : .row)
        }
        guard count != 2 else { return [Row(shape: .row, tiles: 0..<2)] }
        var rows = [Row(shape: .lead, tiles: 0..<1)]
        var next = 1
        while count - next >= 4 {
            rows.append(Row(shape: .block, tiles: next..<next + 4))
            next += 4
        }
        if count - next >= 2 {
            rows.append(Row(shape: .row, tiles: next..<next + 2))
            next += 2
        }
        if count > next { rows.append(Row(shape: .strip, tiles: next..<count)) }
        return rows
    }

    /// The more one did, the larger it is: one across, some of half the width, the rest small.
    static func working(_ count: Int, in room: Room) -> [Row] {
        guard count > 0 else { return [] }
        guard room.columns == 2 else { return rows(counts(count, columns: room.columns), .row) }
        guard room.hasThirds, count > 4 else {
            return rows((count % 2 == 1 ? [1] : []) + Array(repeating: 2, count: count / 2), .row)
        }
        let large = [[1, 2], [2, 2], [1, 2, 2]][count % 3]
        return rows(large + Array(repeating: 3, count: (count - large.reduce(0, +)) / 3), .row)
    }

    /// As it was when the person began to look, and below it those that came since. Of the tiles
    /// that are there none moves; one alone in its row makes room for the next.
    static func kept(_ begun: Int, of count: Int, in room: Room, _ plan: (Int) -> [Row]) -> [Row] {
        guard begun > 0, begun < count else { return plan(count) }
        return plan(begun)
            + stride(from: begun, to: count, by: room.columns).map {
                Row(shape: .row, tiles: $0..<min($0 + room.columns, count))
            }
    }

    /// All small, as one knows them. What's new comes below them.
    static func pinned(_ count: Int, in room: Room) -> [Row] { rows(counts(count, columns: room.pins), .pins) }

    /// Those beside each other differ by one from row to row at most, the fuller ones last.
    private static func counts(_ count: Int, columns: Int) -> [Int] {
        guard count > 0 else { return [] }
        let rows = (count + columns - 1) / columns
        return (0..<rows).map { count / rows + ($0 >= rows - count % rows ? 1 : 0) }
    }

    private static func rows(_ counts: [Int], _ shape: Shape) -> [Row] {
        var next = 0
        return counts.map { count in
            defer { next += count }
            return Row(shape: shape, tiles: next..<next + count)
        }
    }

    /// The one that did most first. Those that were there stay where they are, as nothing may
    /// move while the person looks.
    static func order(_ ids: [String], after before: [String] = [], calls: [String: Int]) -> [String] {
        let known = before.filter(Set(ids).contains)
        let new = ids.filter { !known.contains($0) }.enumerated().sorted {
            (calls[$1.element] ?? 0, $0.offset) < (calls[$0.element] ?? 0, $1.offset)
        }
        return known + new.map(\.element)
    }
}
