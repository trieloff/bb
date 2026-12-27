import SwiftUI

/// How long a coordinator's issues or threads took until they were closed: one
/// value for each of the last 14 days, the median of what was closed that day.
struct Pace: Equatable, Sendable, Identifiable {
    enum State: Equatable, Sendable {
        case resting, working
        /// The most urgent thing it wants.
        case waiting(Attention.Entry.Kind)
    }

    /// The coordinator's thread.
    let id: String
    /// Nil for a day on which nothing was closed. The oldest comes first.
    var hours: [Double?]
    var state = State.resting
    /// How long it has stood still.
    var stillFor: String?

    static let explanation = "Higher is slower"

    /// The hours from which on it's slow, and too slow.
    static let slow = 8.0
    static let slowest = 24.0

    /// How long it took on most of the last three days on which anything was closed.
    var lately: Double? {
        let last = hours.compactMap(\.self).suffix(3).sorted()
        return last.isEmpty ? nil : last[last.count / 2]
    }

    /// Two days make a line.
    var hasLine: Bool { hours.count { $0 != nil } > 1 }

    /// "Closed after 1.2 days", on the last day anything was.
    var caption: String? {
        hours.last { $0 != nil }?.map { "Closed after \(Self.duration(hours: $0))" }
    }

    static func duration(hours: Double) -> String {
        if hours < 1 { return "\(max(1, Int((hours * 60).rounded()))) min" }
        if hours < 36 { return "\(Int(hours.rounded())) h" }
        return "\((hours / 24).formatted(.number.precision(.fractionLength(0...1)))) days"
    }

    /// Where a value lies, from 0 at the top to 1. From six minutes to four days
    /// is a long way, so each step up is ten times as long.
    static func height(of hours: Double) -> Double {
        0.93 - (log10(min(100, max(0.1, hours))) + 1) / 3 * 0.86
    }

    /// The days in a row that have a value, each as a line of its own.
    func runs(in size: CGSize) -> [[CGPoint]] {
        guard hours.count > 1 else { return [] }
        let step = size.width / Double(hours.count - 1)
        var runs: [[CGPoint]] = [[]]
        for (day, value) in hours.enumerated() {
            if let value {
                runs[runs.count - 1].append(
                    CGPoint(x: Double(day) * step, y: Self.height(of: value) * size.height))
            } else if !runs[runs.count - 1].isEmpty {
                runs.append([])
            }
        }
        return runs.filter { !$0.isEmpty }
    }

    /// One curve through all days that have a value, and what's before the first and
    /// after the last of them, where it's only assumed to go on as it was.
    func curve(in size: CGSize) -> (known: Path, assumed: Path) {
        let points = runs(in: size).flatMap(\.self)
        var assumed = Path()
        guard let first = points.first, let last = points.last else { return (Path(), assumed) }
        if first.x > 0 { assumed.addLines([CGPoint(x: 0, y: first.y), first]) }
        if last.x < size.width { assumed.addLines([last, CGPoint(x: size.width, y: last.y)]) }
        return (Path(through: points), assumed)
    }

    /// One curve from edge to edge, as if it had always been as on the first day known and
    /// went on as on the last.
    func course(in size: CGSize) -> Path {
        var points = runs(in: size).flatMap(\.self)
        guard let first = points.first, let last = points.last else { return Path() }
        if first.x > 0 { points.insert(CGPoint(x: 0, y: first.y), at: 0) }
        if last.x < size.width { points.append(CGPoint(x: size.width, y: last.y)) }
        return Path(through: points)
    }

    /// Every two days as one, for where there's no room for all.
    var byTwos: Pace {
        var pace = self
        pace.hours = stride(from: 0, to: hours.count, by: 2).map { day in
            let known = hours[day..<min(day + 2, hours.count)].compactMap { $0.map { log10(max(0.1, $0)) } }
            return known.isEmpty ? nil : pow(10, known.reduce(0, +) / Double(known.count))
        }
        return pace
    }

    /// Where the line is now, or was last.
    func end(in height: Double) -> Double {
        Self.height(of: hours.last { $0 != nil }?.map(\.self) ?? 1) * height
    }
}

extension [Pace] {
    /// Day by day, how long it took at most among this share of all. Whoever closed nothing
    /// on a day counts as on the closest day they did.
    func level(_ share: Double) -> Pace {
        let known = map(\.hours).filter { $0.contains { $0 != nil } }
        let days = known.map(\.count).max() ?? 0
        let hours = (0..<days).map { day -> Double? in
            let sorted = known.compactMap { $0.closest(to: day) }.sorted()
            return sorted.isEmpty
                ? nil : sorted[Swift.min(sorted.count - 1, Int(Double(sorted.count) * share))]
        }
        return Pace(id: "\(share)", hours: hours)
    }
}

extension [Double?] {
    fileprivate func closest(to day: Int) -> Double? {
        for distance in indices {
            for index in [day - distance, day + distance] where indices.contains(index) {
                if let value = self[index] { return value }
            }
        }
        return nil
    }
}

extension Path {
    /// What lies under a curve, down to there.
    func closed(at floor: Double) -> Path {
        guard let end = currentPoint else { return self }
        var area = self
        area.addLine(to: CGPoint(x: end.x, y: floor))
        area.addLine(to: CGPoint(x: boundingRect.minX, y: floor))
        area.closeSubpath()
        return area
    }

    /// A smooth curve through points from left to right. It never swings past them,
    /// so between two days it's never slower than on either.
    init(through points: [CGPoint]) {
        self.init()
        guard let first = points.first else { return }
        move(to: first)
        let slopes = zip(points, points.dropFirst()).map { ($1.y - $0.y) / ($1.x - $0.x) }
        // At a peak or a hollow it's level.
        let turns = [slopes.first ?? 0]
            + zip(slopes, slopes.dropFirst()).map { $0 * $1 > 0 ? 2 * $0 * $1 / ($0 + $1) : 0 }
            + [slopes.last ?? 0]
        for index in points.indices.dropFirst() {
            let from = points[index - 1]
            let to = points[index]
            let third = (to.x - from.x) / 3
            addCurve(
                to: to,
                control1: CGPoint(x: from.x + third, y: from.y + turns[index - 1] * third),
                control2: CGPoint(x: to.x - third, y: to.y - turns[index] * third))
        }
    }
}

extension GraphicsContext {
    /// The days without a value stay faint: the line only passes over them.
    fileprivate func draw(
        _ runs: [[CGPoint]], to floor: Double, _ color: Color, width: Double, fill opacity: Double
    ) {
        let bridges = zip(runs, runs.dropFirst()).compactMap { before, after in
            before.last.flatMap { from in after.first.map { [from, $0] } }
        }
        fill(bridges, to: floor, color, opacity * 0.35)
        stroke(bridges, color.opacity(0.4), width: width * 0.6)
        fill(runs, to: floor, color, opacity)
        stroke(runs, color, width: width)
    }

    fileprivate func fill(_ runs: [[CGPoint]], to floor: Double, _ color: Color, _ opacity: Double) {
        let shading = Shading.linearGradient(
            Gradient(colors: [color.opacity(min(1, opacity * 1.5)), color.opacity(opacity * 0.12)]),
            startPoint: .zero, endPoint: CGPoint(x: 0, y: floor))
        for run in runs where run.count > 1 {
            fill(Path(through: run).closed(at: floor), with: shading)
        }
    }

    fileprivate func stroke(_ runs: [[CGPoint]], _ color: Color, width: Double) {
        let style = StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round)
        for run in runs {
            // A day alone is a dot.
            let points = run.count == 1 ? [run[0], CGPoint(x: run[0].x + 0.1, y: run[0].y)] : run
            stroke(Path(through: points), with: .color(color), style: style)
        }
    }
}

/// One coordinator's line. It ends in a green dot while it works, in a sign when
/// it waits for the person, and in dots when it stands still.
struct PaceLine: View {
    let pace: Pace
    var tone = Tone.plain
    /// Instead of the tone's, where the line stands on plain paper.
    var shade: Shade?
    var width = 2.4
    /// How large the sign at its end is; 0 for a dot.
    var mark = 18.0
    var fill = 0.22
    /// Free to the right of the end.
    var margin = 0.0
    /// Free below the sign, where one that's taller than others would touch the edge.
    var foot = 0.0
    /// Whether to say how long it has stood still, where there's room for it.
    var saysTime = true

    @Environment(\.self) private var environment

    var body: some View {
        GeometryReader { geometry in
            let height = geometry.size.height
            let right = max(0, geometry.size.width - margin - (mark > 0 ? mark + 5 : 4))
            // The 14 days make room for the time since.
            let days = CGSize(width: stands ? right * 0.6 : right, height: height - 3)
            let end = pace.end(in: days.height)
            let color = (shade ?? tone.line).resolve(in: environment)
            Canvas { context, _ in
                let runs = pace.runs(in: days)
                context.draw(runs, to: height, color, width: width, fill: fill)
                if stands, !saysTime || pace.stillFor == nil {
                    context.dots(from: days.width + 8, to: right - 2, at: end, color, width: width)
                }
            }
            if stands, saysTime, let time = pace.stillFor {
                HStack(spacing: 5) {
                    dots
                    Text(time).bold().monospacedDigit().fixedSize()
                    dots
                }
                .foregroundStyle(signShade)
                .frame(width: max(0, right - days.width - 10))
                .position(x: days.width + 8 + (right - days.width - 10) / 2, y: max(end, 9))
            }
            sign
                .position(
                    x: right + (mark > 0 ? 5 + mark / 2 : 0),
                    y: mark > 0 ? min(max(end, mark / 2), height - mark / 2 - foot) : end)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(pace.caption ?? "Nothing closed in 14 days")
    }

    private var stands: Bool { pace.state == .waiting(.stuck) }

    private var signShade: Shade {
        if tone != .plain { return tone.words }
        return switch pace.state {
        case .resting: .softWords
        case .working: .going
        case .waiting(let kind): kind.shade
        }
    }

    private var dots: some View {
        Line()
            .stroke(style: StrokeStyle(lineWidth: width + 0.6, lineCap: .round, dash: [0.1, width * 2.7]))
            .frame(height: width + 1)
    }

    private struct Line: Shape {
        func path(in rect: CGRect) -> Path {
            Path {
                $0.move(to: CGPoint(x: rect.minX, y: rect.midY))
                $0.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
            }
        }
    }

    @ViewBuilder private var sign: some View {
        if mark > 0, case .waiting(let kind) = pace.state {
            Image(systemName: kind.symbol)
                .font(.system(size: mark * 0.86, weight: .semibold))
                .foregroundStyle(signShade)
        } else {
            Circle().fill(signShade).frame(width: mark > 0 ? mark * 0.5 : 7)
        }
    }
}

extension GraphicsContext {
    fileprivate func dots(from start: Double, to end: Double, at y: Double, _ color: Color, width: Double) {
        guard end > start else { return }
        var path = Path()
        path.move(to: CGPoint(x: start, y: y))
        path.addLine(to: CGPoint(x: end, y: y))
        stroke(
            path, with: .color(color),
            style: StrokeStyle(lineWidth: width + 0.6, lineCap: .round, dash: [0.1, width * 2.7]))
    }
}

/// All coordinators' lines together, one curve each. A curve is as yellow and red as
/// it's high, and those that took long lately stand out from the rest.
struct Flock: View {
    let paces: [Pace]
    /// How strong the lines of those that keep up are.
    var strength = 0.34
    /// And of those that took long lately.
    var late = 0.95
    var width = 1.2
    /// Whether every line goes from edge to edge, also where that's only assumed.
    var isWhole = false

    @Environment(\.self) private var environment

    var body: some View {
        Canvas { context, size in
            let shading = GraphicsContext.Shading.linearGradient(
                gradient, startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height))
            let lines = paces.filter(\.hasLine).map { ($0, late: $0.lately ?? 0) }
                .sorted { $0.late < $1.late }
            for (pace, late) in lines {
                let isLate = late > Pace.slow
                let style = StrokeStyle(
                    lineWidth: isLate ? width * 1.6 : width, lineCap: .round, lineJoin: .round)
                context.opacity = isLate ? self.late : strength
                if isWhole {
                    context.stroke(pace.course(in: size), with: shading, style: style)
                    continue
                }
                let curve = pace.curve(in: size)
                context.stroke(curve.known, with: shading, style: style)
                context.opacity *= 0.3
                context.stroke(curve.assumed, with: shading, style: style)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
    }

    /// From the top, where it takes longest. The colours flow into each other.
    private var gradient: Gradient {
        let slow = Pace.height(of: Pace.slow)
        let slowest = Pace.height(of: Pace.slowest)
        let colors = [Shade.slowestLine, .slowLine, .quietLine].map { $0.resolve(in: environment) }
        return Gradient(stops: [
            .init(color: colors[0], location: slowest - 0.03),
            .init(color: colors[1], location: slowest + 0.05),
            .init(color: colors[1], location: slow - 0.03),
            .init(color: colors[2], location: slow + 0.09),
        ])
    }

    private var spoken: String {
        let working = paces.count { $0.state == .working }
        let late = paces.count { ($0.lately ?? 0) > Pace.slow }
        return "\(paces.count) coordinators, \(working) at work"
            + (late > 0 ? ", \(late) slow lately" : "")
    }
}

extension Attention {
    /// Every coordinator's line with what it wants, the most urgent first.
    func paces(
        _ lines: [(id: String, hours: [Double?])], working: Set<String>, at now: Date = .now
    ) -> [Pace] {
        var wants: [String: Entry] = [:]
        for entry in entries.sorted(by: Entry.comesBefore) {
            for id in Set([entry.threadID, entry.coordinator?.threadID].compactMap(\.self))
            where wants[id] == nil {
                wants[id] = entry
            }
        }
        let paces = lines.map { line -> (Pace, Int) in
            let entry = wants[line.id]
            return (
                Pace(
                    id: line.id, hours: line.hours,
                    state: entry.map { .waiting($0.kind) }
                        ?? (working.contains(line.id) ? .working : .resting),
                    stillFor: entry?.kind == .stuck ? entry?.since.span(until: now) : nil),
                entry?.rank ?? 9
            )
        }
        return paces.enumerated().sorted { ($0.element.1, $0.offset) < ($1.element.1, $1.offset) }
            .map(\.element.0)
    }
}
