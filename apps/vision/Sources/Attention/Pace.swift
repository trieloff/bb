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

    static let explanation =
        "One line per coordinator, 14 days until now. Higher means things take longer."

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

    /// Where the line is now, or was last.
    func end(in height: Double) -> Double {
        Self.height(of: hours.last { $0 != nil }?.map(\.self) ?? 1) * height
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
            var area = Path()
            area.move(to: CGPoint(x: run[0].x, y: floor))
            run.forEach { area.addLine(to: $0) }
            area.addLine(to: CGPoint(x: run[run.count - 1].x, y: floor))
            area.closeSubpath()
            fill(area, with: shading)
        }
    }

    fileprivate func stroke(_ runs: [[CGPoint]], _ color: Color, width: Double) {
        let style = StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round)
        for run in runs {
            // A day alone is a dot.
            let points = run.count == 1 ? [run[0], CGPoint(x: run[0].x + 0.1, y: run[0].y)] : run
            stroke(Path { $0.addLines(points) }, with: .color(color), style: style)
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
                    Text(time).fontWeight(.bold).monospacedDigit().fixedSize()
                    dots
                }
                .foregroundStyle(signShade)
                .frame(width: max(0, right - days.width - 10))
                .position(x: days.width + 8 + (right - days.width - 10) / 2, y: max(end, 9))
            }
            sign
                .position(
                    x: right + (mark > 0 ? 5 + mark / 2 : 0),
                    y: mark > 0 ? min(max(end, mark / 2), height - mark / 2) : end)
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

/// All coordinators' lines together.
struct Flock: View {
    let paces: [Pace]
    var tone = Tone.plain
    /// How strong the lines of those that want nothing are.
    var strength = 0.24
    var width = 1.1
    var fill = 0.04
    var margin = 0.0
    /// How large the signs of those that wait are; 0 for dots, and no lines of
    /// their own colour.
    var mark = 0.0

    @Environment(\.self) private var environment

    var body: some View {
        GeometryReader { geometry in
            let height = geometry.size.height
            let right = max(0, geometry.size.width - margin - (mark > 0 ? mark + 3 : 5))
            let size = CGSize(width: right, height: height - 3)
            Canvas { context, _ in
                let quiet = tone.line.resolve(in: environment)
                for pace in paces where !stepsForward(pace) {
                    let runs = pace.runs(in: size)
                    let isWorking = pace.state == .working
                    context.fill(runs, to: height, quiet, fill)
                    context.draw(
                        runs, to: height,
                        quiet.opacity(isWorking ? min(1, strength * 1.7) : strength), width: width,
                        fill: 0)
                }
                for pace in paces.reversed() where stepsForward(pace) {
                    guard case .waiting(let kind) = pace.state else { continue }
                    context.draw(
                        pace.runs(in: size), to: height, shade(kind).resolve(in: environment),
                        width: kind == .ready ? 1.7 : 2.8, fill: 0)
                }
                for pace in paces where pace.hasLine {
                    guard let (shade, side) = dot(pace) else { continue }
                    let y = pace.end(in: size.height)
                    context.fill(
                        Path(ellipseIn: CGRect(x: right - side / 2, y: y - side / 2, width: side, height: side)),
                        with: .color(shade.resolve(in: environment)))
                }
            }
            ForEach(signs(in: height), id: \.id) { sign in
                Image(systemName: sign.kind.symbol)
                    .font(.system(size: mark * 0.88, weight: .semibold))
                    .foregroundStyle(shade(sign.kind))
                    .position(x: right + 3 + mark / 2, y: sign.y)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
    }

    private func shade(_ kind: Attention.Entry.Kind) -> Shade {
        tone == .plain ? kind.shade : tone.words
    }

    private func stepsForward(_ pace: Pace) -> Bool {
        if mark > 0, case .waiting(let kind) = pace.state { return kind != .loose }
        return false
    }

    private func dot(_ pace: Pace) -> (Shade, Double)? {
        switch pace.state {
        case .resting: nil
        case .working: (tone == .plain ? .going : tone.words, 7)
        case .waiting(.loose): nil
        case .waiting(let kind): mark > 0 ? nil : (shade(kind), 10)
        }
    }

    private struct Sign {
        let id: String
        let kind: Attention.Entry.Kind
        var y: Double
    }

    /// The most urgent ones there's room for, moved apart where they'd meet.
    private func signs(in height: Double) -> [Sign] {
        guard mark > 0 else { return [] }
        var signs = paces.compactMap { pace -> Sign? in
            guard stepsForward(pace), case .waiting(let kind) = pace.state else { return nil }
            return Sign(id: pace.id, kind: kind, y: pace.end(in: height - 3))
        }
        signs = Array(signs.prefix(max(1, Int(height / mark)))).sorted { $0.y < $1.y }
        for index in signs.indices {
            let least = index == 0 ? mark / 2 : signs[index - 1].y + mark
            signs[index].y = max(signs[index].y, least)
        }
        for index in signs.indices.reversed() {
            let most = index == signs.count - 1 ? height - mark / 2 : signs[index + 1].y - mark
            signs[index].y = min(signs[index].y, most)
        }
        return signs
    }

    private var spoken: String {
        let working = paces.count { $0.state == .working }
        return "\(paces.count) coordinators, \(working) at work"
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
