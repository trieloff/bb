import Foundation

/// How wide the columns of a table are, from what's in them and the room there is.
struct TableWidths: Equatable {
    /// What a column has to hold.
    struct Column: Equatable {
        /// Its name on one line, and the widest word of that.
        var name = 0.0
        var nameWord = 0.0
        /// Each of its cells on one line, and the widest word in any of them.
        var cells: [Double] = []
        var word = 0.0
        var isNumeric = false

        var widest: Double { max(name, cells.max() ?? 0) }
    }

    let widths: [Double]
    let gap: Double
    /// Whether it's wider than its room, and to be pushed aside.
    let isPushed: Bool
    /// What each has to be at least.
    private let least: [Double]

    var whole: Double { widths.reduce(0, +) + gap * Double(max(widths.count - 1, 0)) }

    /// How many columns stay as it's pushed aside: the first, or two if that's a mere number.
    var kept: Int {
        guard isPushed, widths.count > 2 else { return min(1, widths.count - 1) }
        return widths[0] < 44 && widths[0] + widths[1] < 170 ? 2 : 1
    }

    /// At the standard text size. What's no wider than `short` never wraps, nor what's no
    /// wider than `medium` where there's room for that.
    private enum Size {
        static let short = 112.0
        static let medium = 170.0
        /// A name of a word or two never wraps.
        static let name = 64.0
        static let number = 170.0
        /// What a column of sentences gets at least, for a line to have a few words.
        static let sentence = 72.0
        /// Of four or more, where the others leave little: the longer its text, the more.
        static let least = 84.0
        static let good = 140.0
        /// Where it's pushed aside there's room for longer lines.
        static let most = 260.0
        /// From this scale on.
        static let large = 1.3
    }

    /// `scale` is how much larger than usual the text is. While a table is written, it
    /// stays as it was before for as long as that will do.
    init(_ columns: [Column], room: Double, scale: Double, keeping last: Self?) {
        let new = Self(columns, room: room, scale: scale)
        guard let last, last.widths.count == columns.count, last.isPushed == new.isPushed else {
            self = new
            return
        }
        let isRoomy = columns.indices.allSatisfy { last.widths[$0] >= min(new.least[$0], new.widths[$0]) }
        self = isRoomy && Self.lines(columns, last) <= 1.2 * Self.lines(columns, new) ? last : new
    }

    /// About how many lines all rows have together.
    private static func lines(_ columns: [Column], _ widths: Self) -> Double {
        (0..<(columns.first?.cells.count ?? 0)).reduce(0) { sum, row in
            sum + zip(columns, widths.widths).reduce(1) { max($0, ($1.0.cells[row] / $1.1).rounded(.up)) }
        }
    }

    init(_ columns: [Column], room: Double, scale: Double) {
        let gap = room < 500 ? 16.0 : 24
        self.gap = gap
        let free = room - gap * Double(max(columns.count - 1, 0))
        let widest = columns.map { $0.widest }
        guard widest.reduce(0, +) > free else {
            (widths, isPushed, least) = (widest, false, widest)
            return
        }
        // A name may take two lines for what's below it to stand close.
        let cells = columns.map { $0.cells.max() ?? 0 }
        let words = columns.map { max($0.word, $0.nameWord) }
        func needed(_ short: Double, _ sentence: (Double) -> Double) -> [Double] {
            columns.indices.map { index in
                let isShort = cells[index] <= (columns[index].isNumeric ? Size.number : short) * scale
                let wanted = isShort ? cells[index] : min(sentence(cells[index]), cells[index])
                return max(wanted, words[index])
            }
        }
        let isMany = columns.count > 3
        // Two lines, if a name has no more than that to it.
        func roomy(_ widths: [Double]) -> [Double] {
            columns.indices.map { index in
                let name = columns[index].name
                if name <= Size.name * scale { return max(widths[index], name) }
                return max(widths[index], min(name * 0.56, (isMany ? Size.least : Size.short) * scale))
            }
        }
        let easy = needed(Size.medium) { _ in Size.good * scale }
        let kept = needed(Size.short) { cell in
            guard isMany else { return Size.sentence * scale }
            return min(max((cell * 22 * scale).squareRoot(), Size.least * scale), Size.good * scale)
        }
        if let start = [roomy(easy), roomy(kept), kept, isMany ? kept : words].first(where: { $0.reduce(0, +) <= free }) {
            (widths, isPushed, least) = (Self.share(free, from: start, columns, widest), false, start)
            return
        }
        // Two or three always fit a phone. If a word is as wide as that takes, it breaks, but
        // not all of them, as they would with large text.
        if !isMany, scale < Size.large {
            var (left, open) = (free, words.count)
            var start = words
            for index in words.indices.sorted(by: { words[$0] < words[$1] }) {
                start[index] = min(words[index], left / Double(open))
                (left, open) = (left - start[index], open - 1)
            }
            (widths, isPushed, least) = (start, false, start)
            return
        }
        let isPushed = columns.count > 1
        let names = roomy(words)
        // It leaves most of the room to the others, unless a word needs more.
        let widestFirst = room * (scale < Size.large ? 0.42 : 0.5)
        let first = cells[0] > room * 0.34 ? min(max(words[0], room * 0.34), widestFirst) : min(max(cells[0], names[0]), widestFirst)
        // For all of a column to be seen beside the one that stays.
        let most = min(room - first - gap, Size.most * scale)
        widths = columns.indices.map { index in
            guard isPushed else { return free }
            if index == 0 { return first }
            let cell = cells[index]
            let wanted = cell <= Size.medium * scale ? cell : min((cell * 160 * scale).squareRoot(), cell)
            return min(max(wanted, names[index]), most)
        }
        (self.isPushed, least) = (isPushed, widths)
    }

    /// Hands out what's left, bit by bit to the column that makes the rows the least high.
    private static func share(_ free: Double, from start: [Double], _ columns: [Column], _ widest: [Double]) -> [Double] {
        var widths = start
        var left = free - start.reduce(0, +)
        let step = max(left / 48, 1)
        let rows = columns.map(\.cells.count).max() ?? 0
        while left > 0.5 {
            var gains = [Double](repeating: 0, count: columns.count)
            for row in 0..<rows {
                var (first, second, highest) = (1.0, 1.0, -1)
                for index in columns.indices where columns[index].cells.indices.contains(row) {
                    let lines = columns[index].cells[row] / widths[index]
                    if lines > first {
                        (first, second, highest) = (lines, first, index)
                    } else if lines > second {
                        second = lines
                    }
                    // Not the highest of its row, but it may be next.
                    if lines > 1 { gains[index] += 0.05 * lines * step / (widths[index] + step) }
                }
                guard highest >= 0 else { continue }
                gains[highest] += first - max(second, columns[highest].cells[row] / (widths[highest] + step))
            }
            let open = columns.indices.filter { widths[$0] < widest[$0] - 0.01 }
            guard let index = open.max(by: { gains[$0] < gains[$1] }) else { break }
            // With all cells on one line, the names are left.
            let more = min(step, left, widest[index] - widths[index])
            widths[index] += more
            left -= more
        }
        return widths
    }
}
