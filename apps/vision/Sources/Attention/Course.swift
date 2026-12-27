import SwiftUI

/// A coordinator's days as one line from edge to edge, worked out for a size: to draw, to
/// go along and to clip with. Before the first day known it's as on that day, and after the
/// last as on the last. How sure it is of each part can be seen from how that's drawn.
struct Course: Equatable, Sendable {
    /// What lies between two points: two days in a row, days without a value, or days
    /// before the first that has one or after the last.
    enum Stretch: Sendable { case known, between, edge }

    let size: CGSize
    /// Where today is: at the edge, or before it if the coordinator stands still or the line
    /// ends in the dot of its work.
    let today: Double
    let state: Pace.State
    private let points: [CGPoint]
    private let turns: [Double]
    private let stretches: [Stretch]

    /// - Parameters:
    ///   - still: the share of the width the days get if it stands still.
    ///   - endsAtWork: whether nothing comes after the dot it has while it works.
    init(_ pace: Pace, in size: CGSize, still: Double = 0.72, endsAtWork: Bool = false) {
        self.size = size
        state = pace.state
        let end = size.width - Self.workMargin
        today =
            switch pace.state {
            case .waiting(.stuck): size.width * still
            case .working where endsAtWork && end > Self.workMargin: end
            default: size.width
            }
        var points: [CGPoint] = []
        var stretches: [Stretch] = []
        if pace.hours.count > 1, size.width > 0, size.width.isFinite, size.height.isFinite {
            let step = today / Double(pace.hours.count - 1)
            var last: Int?
            for (day, hours) in pace.hours.enumerated() {
                guard let hours else { continue }
                let point = CGPoint(x: Double(day) * step, y: Pace.height(of: hours) * size.height)
                if let last {
                    stretches.append(day - last == 1 ? .known : .between)
                } else if day > 0 {
                    points.append(CGPoint(x: 0, y: point.y))
                    stretches.append(.edge)
                }
                points.append(point)
                last = day
            }
            if let last, last < pace.hours.count - 1, let end = points.last {
                points.append(CGPoint(x: today, y: end.y))
                stretches.append(.edge)
            }
        }
        self.points = points
        self.stretches = stretches
        turns = Path.turns(through: points)
    }

    /// Without a single day known there's nothing to draw.
    var isEmpty: Bool { points.isEmpty }

    var standsStill: Bool { state == .waiting(.stuck) }

    /// Where the line is today.
    var end: CGPoint { points.last ?? CGPoint(x: today, y: size.height) }

    /// How high the line is there.
    func height(at x: Double) -> Double {
        guard let first = points.first else { return size.height }
        guard x > first.x else { return first.y }
        guard let index = points.indices.dropFirst().first(where: { points[$0].x >= x }) else {
            return end.y
        }
        let width = points[index].x - points[index - 1].x
        return point(in: index, at: (x - points[index - 1].x) / width).y
    }

    /// Along which the line is that close to a place.
    func stretch(near place: CGRect, within distance: Double) -> ClosedRange<Double>? {
        guard !isEmpty else { return nil }
        let near = stride(from: max(0, place.minX - distance), through: place.maxX + distance, by: 0.5)
            .filter { x in
                let y = height(at: x)
                return hypot(
                    max(place.minX - x, 0, x - place.maxX), max(place.minY - y, 0, y - place.maxY))
                    < distance
            }
        return near.first.flatMap { first in near.last.map { first...$0 } }
    }

    /// All of it in one, up to today.
    var line: Path { path(over: stretches.indices) }

    /// Up to the edge, also if it stands still.
    private var edge: Path {
        var edge = line
        if !isEmpty, today < size.width { edge.addLine(to: CGPoint(x: size.width, y: end.y)) }
        return edge
    }

    /// The part of the size that lies below the line, and the one above it.
    var below: Path { closed(at: size.height) }
    var above: Path { closed(at: 0) }

    private func closed(at floor: Double) -> Path { isEmpty ? Path() : edge.closed(at: floor) }

    /// The parts of one kind, each as a line of its own.
    func parts(_ kind: Stretch) -> [Path] {
        var parts: [Path] = []
        var first: Int?
        for index in 0...stretches.count {
            if index < stretches.count, stretches[index] == kind {
                first = first ?? index
            } else if let start = first {
                parts.append(path(over: start..<index))
                first = nil
            }
        }
        return parts
    }

    /// Days with a value that have none on either side.
    var loneDays: [CGPoint] {
        points.indices.compactMap { index in
            let before = index > 0 ? stretches[index - 1] : nil
            let after = index < stretches.count ? stretches[index] : nil
            let isEdge = index == 0 && after == .edge || index == points.count - 1 && before == .edge
            return isEdge || before == .known || after == .known ? nil : points[index]
        }
    }

    /// Dots along the days without a value, as far from each other whether it's level or steep.
    func dots(every distance: Double) -> [CGPoint] {
        stretches.indices.flatMap { index -> [CGPoint] in
            guard stretches[index] != .known, distance > 0 else { return [] }
            let samples = (0...24).map { point(in: index + 1, at: Double($0) / 24) }
            var lengths = [0.0]
            for (from, to) in zip(samples, samples.dropFirst()) {
                lengths.append(lengths[lengths.count - 1] + hypot(to.x - from.x, to.y - from.y))
            }
            let length = lengths[lengths.count - 1]
            let count = max(1, Int((length / distance).rounded()))
            // Next to a day there's its own dot or its line, but not at the edges.
            let isOpen = stretches[index] == .edge
            let first = isOpen && index == 0 ? 0 : 1
            let last = isOpen && index == stretches.count - 1 ? count : count - 1
            guard first <= last else { return [] }
            return (first...last).map { dot in
                let place = length * Double(dot) / Double(count)
                let next = max(1, lengths.firstIndex { $0 >= place } ?? 24)
                let step = lengths[next] - lengths[next - 1]
                let share = step > 0 ? (place - lengths[next - 1]) / step : 0
                let (from, to) = (samples[next - 1], samples[next])
                return CGPoint(x: from.x + (to.x - from.x) * share, y: from.y + (to.y - from.y) * share)
            }
        }
    }

    private func path(over range: Range<Int>) -> Path {
        var path = Path()
        guard !range.isEmpty else { return path }
        path.move(to: points[range.lowerBound])
        for index in range {
            path.addCurve(from: points[index], to: points[index + 1], turns[index], turns[index + 1])
        }
        return path
    }

    /// Between the point before that one and itself, from 0 to 1.
    private func point(in index: Int, at share: Double) -> CGPoint {
        let (from, to) = (points[index - 1], points[index])
        let third = (to.x - from.x) / 3
        let rest = 1 - share
        let y =
            rest * rest * rest * from.y + 3 * rest * rest * share * (from.y + turns[index - 1] * third)
            + 3 * rest * share * share * (to.y - turns[index] * third) + share * share * share * to.y
        return CGPoint(x: from.x + (to.x - from.x) * share, y: y)
    }
}

extension Path {
    /// How steep a curve is at each of the points it goes through. At a peak or a hollow
    /// it's level, so it never swings past them.
    fileprivate static func turns(through points: [CGPoint]) -> [Double] {
        let slopes = zip(points, points.dropFirst()).map { ($1.y - $0.y) / ($1.x - $0.x) }
        return [slopes.first ?? 0]
            + zip(slopes, slopes.dropFirst()).map { $0 * $1 > 0 ? 2 * $0 * $1 / ($0 + $1) : 0 }
            + [slopes.last ?? 0]
    }

    /// In thirds of the way, a curve goes to the right as evenly as time.
    fileprivate mutating func addCurve(from: CGPoint, to: CGPoint, _ leaving: Double, _ arriving: Double) {
        let third = (to.x - from.x) / 3
        addCurve(
            to: to, control1: CGPoint(x: from.x + third, y: from.y + leaving * third),
            control2: CGPoint(x: to.x - third, y: to.y - arriving * third))
    }

    /// A smooth curve through points from left to right. It never swings past them,
    /// so between two days it's never slower than on either.
    init(through points: [CGPoint]) {
        self.init()
        guard let first = points.first else { return }
        move(to: first)
        let turns = Self.turns(through: points)
        for index in points.indices.dropFirst() {
            addCurve(from: points[index - 1], to: points[index], turns[index - 1], turns[index])
        }
    }

    /// What lies under a curve, down to there.
    func closed(at floor: Double) -> Path {
        guard let end = currentPoint else { return self }
        var area = self
        area.addLine(to: CGPoint(x: end.x, y: floor))
        area.addLine(to: CGPoint(x: boundingRect.minX, y: floor))
        area.closeSubpath()
        return area
    }

    init(around center: CGPoint, _ radius: Double) {
        self.init(
            ellipseIn: CGRect(
                x: center.x - radius, y: center.y - radius, width: 2 * radius, height: 2 * radius))
    }

    fileprivate init(around centers: [CGPoint], _ radius: Double) {
        self.init()
        for center in centers { addPath(Path(around: center, radius)) }
    }
}

extension Course {
    /// What becomes of days on which nothing was closed.
    enum Gaps: Sendable { case dotted, faint, drawn }

    /// The colours of a line: as slow as it is, and for its dot while the coordinator works.
    struct Tint: Equatable, Sendable {
        var quiet: Shade
        var slow: Shade
        var slowest: Shade
        var work: Shade
        /// Around that dot, so that it shows on any ground.
        var ring: Shade

        /// On a deep colour, as a card has it.
        static let onColor = Tint(
            quiet: Shade(.white),
            slow: Shade(Color(hex: 0xFFD489), dark: Color(hex: 0xFFC970), glass: Color(hex: 0xFFD489)),
            slowest: Shade(
                Color(hex: 0xFFC0B8), dark: Color(hex: 0xFFA79F), glass: Color(hex: 0xFFC0B8)),
            work: Shade(Color(hex: 0x00936F), dark: Color(hex: 0x5AD8B4)),
            ring: Shade(.white, dark: .black))

        /// From the top, where it takes longest. The colours flow into each other.
        func gradient(in scheme: ColorScheme) -> Gradient {
            let slow = Pace.height(of: Pace.slow)
            let slowest = Pace.height(of: Pace.slowest)
            let colors = [self.slowest, self.slow, quiet].map { $0.color(in: scheme) }
            return Gradient(stops: [
                .init(color: colors[0], location: slowest - 0.03),
                .init(color: colors[1], location: slowest + 0.05),
                .init(color: colors[1], location: slow - 0.03),
                .init(color: colors[2], location: slow + 0.09),
            ])
        }
    }
}

extension GraphicsContext {
    /// The days themselves. If the coordinator stands still, dots follow up to the edge.
    /// - Parameter covered: where something lies on the line, so that no dot is there.
    func draw(
        _ course: Course, with shading: Shading, width: Double, gaps: Course.Gaps = .dotted,
        still: Shading? = nil, hasStill: Bool = true, covered: ClosedRange<Double>? = nil
    ) {
        guard !course.isEmpty else { return }
        let isFree = { (dot: CGPoint) in covered.map { !$0.contains(dot.x) } ?? true }
        let style = StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round)
        if gaps == .drawn {
            stroke(course.line, with: shading, style: style)
        } else {
            if gaps == .faint {
                var faint = self
                faint.opacity *= 0.4
                let thin = StrokeStyle(lineWidth: width * 0.6, lineCap: .round, lineJoin: .round)
                for part in course.parts(.between) { faint.stroke(part, with: shading, style: thin) }
            } else {
                fill(Path(around: course.dots(every: width * 2.3).filter(isFree), width * 0.46), with: shading)
            }
            for part in course.parts(.known) { stroke(part, with: shading, style: style) }
            fill(
                Path(around: course.loneDays.filter(isFree), width * (gaps == .faint ? 0.5 : 0.95)),
                with: shading)
        }
        let end = min(course.size.width, covered?.lowerBound ?? .infinity)
        guard hasStill, course.standsStill, course.today + width * 2.6 < end else { return }
        let y = course.end.y
        stroke(
            Path {
                $0.addLines([
                    .init(x: course.today + width * 2.6, y: y), .init(x: end, y: y),
                ])
            },
            with: still ?? shading,
            style: StrokeStyle(lineWidth: width + 0.4, lineCap: .round, dash: [0.1, width * 2.4]))
    }

    /// The same in its colours. If nothing was closed at all, a row of dots says so.
    func draw(
        _ course: Course, in tint: Course.Tint, width: Double, scheme: ColorScheme,
        covered: ClosedRange<Double>? = nil
    ) {
        guard !course.isEmpty else {
            var faint = self
            faint.opacity *= 0.75
            return faint.fill(
                Path(around: course.quietDays, width * 0.58),
                with: .color(tint.quiet.color(in: scheme)))
        }
        draw(
            course,
            with: .linearGradient(
                tint.gradient(in: scheme), startPoint: .zero,
                endPoint: CGPoint(x: 0, y: course.size.height)),
            width: width, still: .color(tint.slowest.color(in: scheme)), covered: covered)
    }

    /// A dot where today is while the coordinator works. At rest there's none.
    func drawWork(on course: Course, in tint: Course.Tint, spare: Double = 0, scheme: ColorScheme) {
        guard course.state == .working, let place = course.workPlace(spare: spare) else { return }
        fill(Path(around: place, Course.dot + 2.6), with: .color(tint.ring.color(in: scheme)))
        fill(Path(around: place, Course.dot), with: .color(tint.work.color(in: scheme)))
    }
}

extension Course {
    static let dot = 5.0
    private static let workMargin = dot + 8

    /// Two weeks in which nothing was closed: a dot for each day, at the bottom.
    var quietDays: [CGPoint] {
        let margin = 15.0
        guard size.width > 2 * margin, size.width.isFinite else { return [] }
        return (0..<14).map { day in
            CGPoint(
                x: margin + (size.width - 2 * margin) * Double(day) / 13,
                y: Pace.height(of: 0) * size.height)
        }
    }

    /// The dot's middle: on the line, and whole.
    var workPlace: CGPoint? { workPlace(spare: 0) }

    /// - Parameter spare: how much there's to draw on above and below the size.
    func workPlace(spare: Double) -> CGPoint? {
        let margin = Self.workMargin
        let least = margin - spare
        guard size.width > 2 * margin, size.height > 2 * least else { return nil }
        let x = size.width - margin
        let y = isEmpty ? size.height : height(at: x)
        return CGPoint(x: x, y: min(max(y, least), size.height - least))
    }
}

/// A coordinator's line by itself, from edge to edge of whatever it lies on: dots for days
/// without a value, dots up to the edge if it stands still, and a green one where it ends
/// while it works.
struct CourseLine: View {
    let pace: Pace
    var tint = Course.Tint.onColor
    var width = 2.6
    /// How much it may draw above and below its place, for the dot to stay on a low line.
    var spare = 0.0

    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Canvas { context, size in
            let course = Course(
                pace, in: CGSize(width: size.width, height: size.height - 2 * spare), endsAtWork: true)
            context.translateBy(x: 0, y: spare)
            context.draw(course, in: tint, width: width, scheme: scheme)
            context.drawWork(on: course, in: tint, spare: spare, scheme: scheme)
        }
        .padding(.vertical, -spare)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(pace.caption ?? "Nothing closed in 14 days")
    }
}

/// To cut or fill along a coordinator's line. Without a line there's nothing below it.
struct CourseShape: Shape {
    enum Side: Sendable { case above, below }

    let pace: Pace
    let side: Side

    func path(in rect: CGRect) -> Path {
        let course = Course(pace, in: rect.size, endsAtWork: true)
        let path =
            switch side {
            case .above: course.isEmpty ? Path(CGRect(origin: .zero, size: rect.size)) : course.above
            case .below: course.below
            }
        return path.offsetBy(dx: rect.minX, dy: rect.minY)
    }
}
