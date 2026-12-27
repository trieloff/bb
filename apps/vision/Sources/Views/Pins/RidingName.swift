import CoreText
import SwiftUI
import Synchronization

/// A coordinator's name as it rides on its line: straight as a plank, tilted as the line
/// below it is, never cutting it, never outside the card and never where its sign is.
/// Worked out once for a name, its days and a size, and kept: only new days or another name
/// may move it, not what the coordinator is at.
struct RidingName: Equatable, Sendable {
    enum Place: Equatable, Sendable {
        /// Resting on the line, or hanging from it.
        case above, below
        /// Where there's room for neither. The line goes on behind the letters.
        case across
    }

    /// Signs without an outline, in colours of their own.
    struct Emoji: Equatable, Sendable {
        let text: String
        let center: CGPoint
    }

    let place: Place
    let lines: Int
    let fontSize: Double
    let angle: Angle
    let letters: Path
    let emoji: [Emoji]
    /// The corners of all of it.
    let corners: [CGPoint]

    /// What it leaves free on a card this tall. The sign's room is there without a sign too,
    /// so a new one never moves the name.
    enum Margin {
        static func leading(_ height: Double) -> Double { height * 0.135 }
        static func trailing(_ height: Double) -> Double { height * 0.45 }
        static func edge(_ height: Double) -> Double { height * 0.08 }
    }

    static func fontSize(_ height: Double) -> Double { height * 0.2115 }

    // MARK: - Kept

    private struct Key: Hashable {
        let name: String
        let hours: [Double?]
        let isLevel: Bool
        let width, height: Double
    }

    private static let kept = Mutex<[Key: RidingName]>([:])

    /// - Parameter isLevel: without a tilt, for who needs more contrast.
    static func on(_ pace: Pace, name: String, in size: CGSize, isLevel: Bool = false) -> RidingName {
        let key = Key(
            name: name, hours: pace.hours, isLevel: isLevel, width: size.width, height: size.height)
        if let known = kept.withLock({ $0[key] }) { return known }
        let placed = RidingName(name, on: pace, in: size, isLevel: isLevel)
        kept.withLock { names in
            if names.count > 200 { names = [:] }
            names[key] = placed
        }
        return placed
    }

    // MARK: - Worked out

    init(_ name: String, on pace: Pace, in size: CGSize, isLevel: Bool = false) {
        // The line is a little narrower while the coordinator works. The name keeps off both.
        let courses = [Pace.State.resting, .working].map {
            Course(Pace(id: pace.id, hours: pace.hours, state: $0), in: size, endsAtWork: true)
        }
        let unit = size.height / 104
        let start = Margin.leading(size.height)
        let block = NameBlock(
            name, width: size.width - start - Margin.trailing(size.height),
            size: Self.fontSize(size.height))
        lines = block.count
        fontSize = block.size

        let middle = start + block.width / 2
        let points = courses.flatMap { course in
            stride(from: start - 2, through: start + block.width + 2, by: 2).map {
                CGPoint(x: $0 - middle, y: course.quietLine ?? course.height(at: $0))
            }
        }
        let edge = Margin.edge(size.height)
        func plank(_ slope: Double, _ middleHeight: Double) -> Plank {
            Plank(
                start: CGPoint(x: start, y: middleHeight - slope * block.width / 2),
                angle: atan(slope), block: block)
        }
        func fits(_ plank: Plank) -> Bool {
            plank.corners.allSatisfy { $0.y >= edge && $0.y <= size.height - edge / 2 }
        }

        let above = Support(of: points, from: .above, isLevel: isLevel, unit: unit)
        let resting = plank(above.slope, above.height - max(5.5 * unit, block.descent + 2.5 * unit))
        let below = Support(of: points, from: .below, isLevel: isLevel, unit: unit)
        let hanging = plank(below.slope, below.height + 5.2 * unit + block.ascent)
        let chosen: Plank
        if fits(resting) {
            (place, chosen) = (.above, resting)
        } else if courses.allSatisfy({ !$0.isEmpty }), fits(hanging) {
            (place, chosen) = (.below, hanging)
        } else {
            let most = Support(of: points, from: .above, without: 0.42, isLevel: isLevel, unit: unit)
            let wished = plank(most.slope, most.height - 5.5 * unit)
            let top = wished.corners.map(\.y).min() ?? 0
            let bottom = wished.corners.map(\.y).max() ?? 0
            let shift = max(edge - top, min(0, size.height - edge - bottom))
            (place, chosen) = (.across, plank(most.slope, most.height - 5.5 * unit + shift))
        }
        angle = Angle(radians: chosen.angle)
        corners = chosen.corners
        let turn = CGAffineTransform(translationX: chosen.start.x, y: chosen.start.y)
            .rotated(by: chosen.angle)
        letters = block.letters.applying(turn)
        emoji = block.emoji.map { Emoji(text: $0.text, center: $0.center.applying(turn)) }
    }

    /// A name put down with the start of its last line there.
    private struct Plank {
        let start: CGPoint
        let angle: Double
        let block: NameBlock

        var corners: [CGPoint] {
            let turn = CGAffineTransform(translationX: start.x, y: start.y).rotated(by: angle)
            return [
                CGPoint(x: 0, y: -block.ascent), CGPoint(x: block.width, y: -block.ascent),
                CGPoint(x: block.width, y: block.descent), CGPoint(x: 0, y: block.descent),
            ].map { $0.applying(turn) }
        }
    }

    /// The straight line that lies closest to a curve without cutting it.
    private struct Support {
        enum Side { case above, below }

        static let steepest = 0.16
        private(set) var slope = 0.0
        /// In the middle of the name.
        private(set) var height = 0.0

        /// - Parameter share: how much of the curve may reach through it.
        init(of points: [CGPoint], from side: Side, without share: Double = 0, isLevel: Bool, unit: Double) {
            var best = Double.infinity
            for step in isLevel ? 0...0 : -16...16 {
                let slope = Double(step) / 16 * Self.steepest
                let heights = points.map { $0.y - slope * $0.x }.sorted()
                let index = Int(Double(heights.count - 1) * share)
                guard heights.indices.contains(index) else { return }
                let height = side == .above ? heights[index] : heights[heights.count - 1 - index]
                let distance = heights.reduce(0) { $0 + abs($1 - height) } / Double(heights.count)
                // A slight tilt is calmer than one that fits a little better.
                let cost = distance + abs(slope) * 12 * unit
                if cost < best { (best, self.slope, self.height) = (cost, slope, height) }
            }
        }
    }
}

extension Course {
    /// How high the dots lie if there's nothing else.
    fileprivate var quietLine: Double? { isEmpty ? Pace.height(of: 0) * size.height : nil }
}

/// A name in one line or two, as large as there's room for, measured from the start of its
/// last line.
struct NameBlock {
    private struct Line {
        let text: String
        let set: CTLine

        init(_ text: String, _ size: Double) {
            self.text = text
            set = CTLineCreateWithAttributedString(
                NSAttributedString(
                    string: text, attributes: [.font: UIFont.systemFont(ofSize: size, weight: .bold)]))
        }

        private init(_ text: String, _ set: CTLine) { (self.text, self.set) = (text, set) }

        var width: Double {
            CTLineGetTypographicBounds(set, nil, nil, nil) - CTLineGetTrailingWhitespaceWidth(set)
        }

        /// What of it can be seen, with y going up from where it stands.
        var ink: CGRect {
            let ink = CTLineGetBoundsWithOptions(set, .useGlyphPathBounds)
            return ink.isNull || ink.isInfinite ? .zero : ink
        }

        func cut(to room: Double, _ size: Double) -> Line {
            guard width > room,
                let cut = CTLineCreateTruncatedLine(set, room, .end, Line("…", size).set)
            else { return self }
            return Line(text, cut)
        }
    }

    let size: Double
    let width: Double
    /// How far the ink reaches up from the last line, and down.
    let ascent: Double
    let descent: Double
    var count: Int { lines.count }
    private let lines: [Line]
    private let leading: Double

    /// The least of its usual size that a name gets before it takes two lines, and after.
    private static let least = (whole: 0.8, any: 0.55)

    init(_ name: String, width room: Double, size usual: Double) {
        let room = max(room, 1)
        let whole = Line(name, usual)
        var texts = [name]
        var least = Self.least.any
        if whole.width * Self.least.whole > room, let halves = Self.halves(of: name, usual) {
            texts = halves
        } else {
            least = min(Self.least.whole, max(least, room / max(whole.width, 1)))
        }
        let widest = texts.map { Line($0, usual).width }.max() ?? 0
        var size = usual * max(least, min(1, room / max(widest, 1)))
        var lines = texts.map { Line($0, size) }
        // The smaller they are, the wider apart letters are set.
        while size > usual * Self.least.any, lines.contains(where: { $0.width > room }) {
            size = max(usual * Self.least.any, size - 0.25)
            lines = texts.map { Line($0, size) }
        }
        if texts.count > 1, lines.contains(where: { $0.width > room }) {
            // Too long for two lines: the first is as full as it can be, and the second is cut.
            texts = Self.filled(name, room, size)
            lines = texts.map { Line($0, size) }
        }
        lines = lines.map { $0.cut(to: room, size) }
        self.size = size
        self.lines = lines
        width = lines.map(\.width).max() ?? 0
        let inks = lines.map(\.ink)
        // Scripts with signs above and below need more than Latin.
        leading = max(size * 1.1, inks.count > 1 ? inks[1].maxY - inks[0].minY + size * 0.05 : 0)
        ascent = max(size * 0.71, inks.first?.maxY ?? 0) + Double(lines.count - 1) * leading
        descent = max(0, -(inks.last?.minY ?? 0))
    }

    /// Broken where a line may break, so that the two are as even as can be.
    private static func halves(of name: String, _ size: Double) -> [String]? {
        breaks(of: name).map { halves in (halves, halves.map { Line($0, size).width }.max() ?? 0) }
            .min { $0.1 < $1.1 }?.0
    }

    /// Broken as late as there's room for.
    private static func filled(_ name: String, _ room: Double, _ size: Double) -> [String] {
        let all = breaks(of: name)
        return all.last { Line($0[0], size).width <= room } ?? all.first ?? [name]
    }

    /// All the ways to make two lines of it, the shortest first line first.
    private static func breaks(of name: String) -> [[String]] {
        let text = name as NSString
        let all = CFRange(location: 0, length: text.length)
        let tokens = CFStringTokenizerCreate(
            nil, text, all, kCFStringTokenizerUnitLineBreak, CFLocaleCopyCurrent())
        var breaks: [[String]] = []
        while CFStringTokenizerAdvanceToNextToken(tokens) != [] {
            let place = CFStringTokenizerGetCurrentTokenRange(tokens).location
            guard place > 0 else { continue }
            let halves = [text.substring(to: place), text.substring(from: place)]
                .map { $0.trimmingCharacters(in: .whitespaces) }
            if halves.allSatisfy({ !$0.isEmpty }) { breaks.append(halves) }
        }
        return breaks
    }

    /// Its outlines, with the start of its last line at zero and y going down.
    var letters: Path {
        let all = CGMutablePath()
        eachRun { _, run, font, base in
            guard !Self.hasColors(font) else { return }
            let count = CTRunGetGlyphCount(run)
            var glyphs = [CGGlyph](repeating: 0, count: count)
            var places = [CGPoint](repeating: .zero, count: count)
            CTRunGetGlyphs(run, CFRange(), &glyphs)
            CTRunGetPositions(run, CFRange(), &places)
            for (glyph, place) in zip(glyphs, places) {
                guard let outline = CTFontCreatePathForGlyph(font, glyph, nil) else { continue }
                all.addPath(
                    outline,
                    transform: CGAffineTransform(
                        a: 1, b: 0, c: 0, d: -1, tx: place.x, ty: base - place.y))
            }
        }
        return Path(all)
    }

    var emoji: [RidingName.Emoji] {
        var all: [RidingName.Emoji] = []
        eachRun { text, run, font, base in
            guard Self.hasColors(font) else { return }
            let range = CTRunGetStringRange(run)
            var place = CGPoint.zero
            CTRunGetPositions(run, CFRange(location: 0, length: 1), &place)
            var (up, down) = (CGFloat.zero, CGFloat.zero)
            let width = CTRunGetTypographicBounds(run, CFRange(), &up, &down, nil)
            all.append(
                RidingName.Emoji(
                    text: (text as NSString).substring(
                        with: NSRange(location: range.location, length: range.length)),
                    center: CGPoint(x: place.x + width / 2, y: base - (up - down) / 2)))
        }
        return all
    }

    private static func hasColors(_ font: CTFont) -> Bool {
        CTFontGetSymbolicTraits(font).contains(.traitColorGlyphs)
    }

    /// Letters of one font at a time, each with how high its line stands.
    private func eachRun(_ use: (String, CTRun, CTFont, Double) -> Void) {
        for (row, line) in lines.enumerated() {
            let base = -Double(lines.count - 1 - row) * leading
            for case let run as CTRun in CTLineGetGlyphRuns(line.set) as NSArray {
                let attributes = CTRunGetAttributes(run) as NSDictionary
                guard let font = attributes[kCTFontAttributeName] else { continue }
                use(line.text, run, font as! CTFont, base)
            }
        }
    }
}
