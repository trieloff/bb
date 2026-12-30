import A2UICore
import Charts
import SwiftUI

struct SurfaceChart: View {
    @Environment(SurfaceModel.self) private var surface
    let node: Node

    var body: some View {
        let kind = SurfaceChartView.Kind(rawValue: node.string(for: "kind") ?? "") ?? .bar
        SurfaceChartView(
            data: SurfaceChartData(
                node.json("data"), x: node.string(for: "x") ?? "", y: node.string(for: "y") ?? "",
                series: node.string(for: "series")),
            kind: kind, title: node.string(for: "title") ?? "", unit: node.string(for: "unit") ?? "",
            isHorizontal: kind == .bar && node.bool(for: "horizontal") == true,
            height: min(480, max(120, node.double(for: "height") ?? 220)),
            isWaiting: surface.calls.isWaiting && node.json("data") == .null)
    }
}

struct SurfaceChartView: View {
    enum Kind: String { case bar, line, area, point }

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityDifferentiateWithoutColor) private var needsMoreThanColour
    let data: SurfaceChartData
    let kind: Kind
    let title, unit: String
    let isHorizontal: Bool
    let height: Double
    /// Its rows are still being calculated.
    var isWaiting = false
    @State private var width = 0.0
    @State private var chosen: String?
    @ScaledMetric(relativeTo: .footnote) private var letter = 7.5

    /// The same as in bb's web app, checked for those who see fewer colours.
    static let colours = [
        Shade(Color(hex: 0x257DE0), dark: Color(hex: 0x338CED)),
        Shade(Color(hex: 0xF47230), dark: Color(hex: 0xE76624)),
        Shade(Color(hex: 0x00B894), dark: Color(hex: 0x00A888)),
        Shade(Color(hex: 0xF2A600), dark: Color(hex: 0xD28E05)),
        Shade(Color(hex: 0xEE7FAC), dark: Color(hex: 0xE24D8B)),
        Shade(Color(hex: 0x008A17), dark: Color(hex: 0x0AAC23)),
    ]

    private struct Mark: Identifiable {
        let id: String
        let x, series: String
        /// Tells apart the pieces of a line with a gap in it.
        let piece: String
        let value: Double
    }

    private var marks: [Mark] {
        data.series.flatMap { name in
            var gaps = 0
            return data.xs.compactMap { x -> Mark? in
                guard let value = data.value(x, name) else {
                    gaps += 1
                    return nil
                }
                return Mark(id: "\(name)\u{0}\(x)", x: x, series: name, piece: "\(name)\u{0}\(gaps)", value: value)
            }
        }
    }

    private var hasLegend: Bool { data.series.count > 1 }
    /// With few bars each can say its number.
    private var namesValues: Bool { kind == .bar && !hasLegend && data.xs.count <= (isHorizontal ? 40 : 8) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !title.isEmpty {
                Text(title).font(.subheadline.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
            }
            if data.xs.isEmpty, isWaiting {
                Color.clear.frame(height: height)
            } else if data.xs.isEmpty {
                Text("No data").font(.subheadline).foregroundStyle(Shade.softWords)
            } else {
                chart
                if hasLegend { legend }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title.isEmpty ? "Chart" : title)
    }

    private var chart: some View {
        Chart {
            ForEach(marks) { mark in drawn(mark) }
            if let chosen, !isHorizontal {
                RuleMark(x: .value("", chosen))
                    .foregroundStyle(Shade.softWords.opacity(0.4))
                    .lineStyle(StrokeStyle(lineWidth: 1))
                    .annotation(
                        position: .top, spacing: 0,
                        overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))
                    ) { tip(chosen) }
            }
        }
        .chartForegroundStyleScale(domain: data.series, range: colours)
        .chartLegend(.hidden)
        .chartXAxis { if isHorizontal { amounts } else { names } }
        .chartYAxis { if isHorizontal { rowNames } else { amounts } }
        .modifier(Choosing(isOn: !isHorizontal, chosen: $chosen))
        .frame(height: isHorizontal ? rowsHeight : height)
        .onGeometryChange(for: Double.self) { $0.size.width } action: { width = $0 }
    }

    private struct Choosing: ViewModifier {
        let isOn: Bool
        @Binding var chosen: String?

        func body(content: Content) -> some View {
            if isOn { content.chartXSelection(value: $chosen) } else { content }
        }
    }

    private var rowsHeight: Double {
        let row = hasLegend ? Double(data.series.count) * 18 + 14 : 32
        return Double(data.xs.count) * row + (namesValues ? 0 : 24)
    }

    private var colours: [Color] { data.series.indices.map { Self.colours[$0].color(in: colorScheme) } }

    // MARK: - Marks

    @ChartContentBuilder
    private func drawn(_ mark: Mark) -> some ChartContent {
        let series = PlottableValue.value("Series", mark.series)
        let x = PlottableValue.value("", mark.x)
        let y = PlottableValue.value("", mark.value)
        switch kind {
        case .bar:
            bar(mark)
                .position(by: series)
                .foregroundStyle(by: series)
                .cornerRadius(4)
                .annotation(position: isHorizontal ? .trailing : .top, spacing: 4) {
                    if namesValues { amount(mark.value) }
                }
                .accessibilityLabel(name(mark))
                .accessibilityValue(SurfaceNumber.text(mark.value, unit: unit))
        case .line, .area:
            if kind == .area {
                AreaMark(x: x, y: y, series: .value("", mark.piece), stacking: .unstacked)
                    .foregroundStyle(by: series)
                    .opacity(0.18)
                    .accessibilityHidden(true)
            }
            LineMark(x: x, y: y, series: .value("", mark.piece))
                .foregroundStyle(by: series)
                .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round, dash: dash(mark.series)))
                .accessibilityLabel(name(mark))
                .accessibilityValue(SurfaceNumber.text(mark.value, unit: unit))
            // One between two gaps has no line.
            if data.xs.count <= 12 || mark.x == chosen {
                PointMark(x: x, y: y).foregroundStyle(by: series).symbol(shape(mark.series)).symbolSize(28)
                    .accessibilityHidden(true)
            }
        case .point:
            PointMark(x: x, y: y)
                .foregroundStyle(by: series)
                .symbol(shape(mark.series))
                .symbolSize(60)
                .accessibilityLabel(name(mark))
                .accessibilityValue(SurfaceNumber.text(mark.value, unit: unit))
        }
    }

    // MARK: - Without colours

    private static let shapes: [BasicChartSymbolShape] = [.circle, .square, .triangle, .diamond, .cross, .pentagon]
    private static let dashes: [[CGFloat]] = [[], [7, 5], [2, 5], [12, 5], [12, 5, 2, 5], [4, 4]]

    /// Its place among those that look different, where colours don't tell; always the first else.
    private func look(_ series: String) -> Int {
        needsMoreThanColour ? (data.series.firstIndex(of: series) ?? 0) % Self.shapes.count : 0
    }

    private func shape(_ series: String) -> BasicChartSymbolShape { Self.shapes[look(series)] }
    private func dash(_ series: String) -> [CGFloat] { Self.dashes[look(series)] }

    private func bar(_ mark: Mark) -> BarMark {
        let thick = hasLegend ? MarkDimension.automatic : .fixed(isHorizontal ? 16 : min(34, slot * 0.7))
        return isHorizontal
            ? BarMark(x: .value("", mark.value), y: .value("", mark.x), height: thick)
            : BarMark(x: .value("", mark.x), y: .value("", mark.value), width: thick)
    }

    private func name(_ mark: Mark) -> String {
        mark.series.isEmpty ? mark.x : "\(mark.x), \(mark.series)"
    }

    private func amount(_ value: Double) -> some View {
        Text(SurfaceNumber.text(value, unit: unit)).font(.footnote).monospacedDigit().foregroundStyle(Shade.softWords)
    }

    // MARK: - Axes

    private var slot: Double { max(4, (max(width, 240) - 44) / Double(max(1, data.xs.count))) }

    /// As many of the names as don't run into each other.
    private var shownNames: [String] {
        let longest = Double(data.xs.map(\.count).max() ?? 1) * letter + 12
        let every = max(1, Int((longest / slot).rounded(.up)))
        return data.xs.enumerated().filter { $0.offset % every == 0 }.map(\.element)
    }

    private var names: some AxisContent {
        let shown = Set(shownNames)
        // Of names it goes through all, whichever it's given.
        return AxisMarks { mark in
            if let name = mark.as(String.self), shown.contains(name) {
                AxisValueLabel(collisionResolution: .disabled).font(.footnote).foregroundStyle(Shade.softWords)
            }
        }
    }

    private var rowNames: some AxisContent {
        AxisMarks(preset: .aligned, position: .leading) { _ in
            AxisValueLabel().font(.footnote).foregroundStyle(Shade.softWords)
        }
    }

    @AxisContentBuilder
    private var amounts: some AxisContent {
        if !(isHorizontal && namesValues) {
            AxisMarks(position: isHorizontal ? .bottom : .leading, values: .automatic(desiredCount: 4)) { value in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(Shade.hairline)
                if let number = value.as(Double.self) {
                    AxisValueLabel(SurfaceNumber.text(number, unit: unit))
                        .font(.footnote)
                        .foregroundStyle(Shade.softWords)
                }
            }
        }
    }

    // MARK: - Words beside it

    private var legend: some View {
        FlowLayout(spacing: 12) {
            ForEach(Array(data.series.enumerated()), id: \.offset) { index, name in key(index, name) }
        }
        .font(.subheadline)
        .foregroundStyle(Shade.softWords)
    }

    private func key(_ index: Int, _ words: String) -> some View {
        HStack(spacing: 6) {
            if needsMoreThanColour, kind != .bar {
                Group {
                    if kind == .point {
                        Self.shapes[index % Self.shapes.count].fill(Self.colours[index]).frame(width: 11)
                    } else {
                        Line().stroke(
                            Self.colours[index],
                            style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: Self.dashes[index % Self.dashes.count])
                        ).frame(width: 30)
                    }
                }
                .frame(height: 11)
            } else {
                RoundedRectangle(cornerRadius: 3).fill(Self.colours[index]).frame(width: 11, height: 11)
            }
            Text(words)
        }
        .accessibilityElement(children: .combine)
    }

    private struct Line: Shape {
        func path(in rect: CGRect) -> Path {
            Path {
                $0.move(to: CGPoint(x: rect.minX, y: rect.midY))
                $0.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
            }
        }
    }

    private func tip(_ x: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(x).fontWeight(.semibold)
            ForEach(Array(data.series.enumerated()), id: \.offset) { index, name in
                let value = data.value(x, name).map { SurfaceNumber.text($0, unit: unit) } ?? "–"
                if hasLegend { key(index, "\(name) \(value)") } else { Text(value) }
            }
        }
        .font(.footnote.monospacedDigit())
        .padding(8)
        .background(.regularMaterial, in: .rect(cornerRadius: 10, style: .continuous))
    }
}
