import SwiftUI

/// What a coordinator's project has open, and how fast work there is resolved.
struct CoordinatorFigures: View {
    let coordinator: Coordinator

    var body: some View {
        if !counts.isEmpty || !coordinator.resolutionHours.isEmpty {
            HStack(alignment: .top, spacing: 12) {
                WrappingRow(spacing: 12, lineSpacing: 2) {
                    ForEach(counts) { CountLabel(count: $0) }
                }
                Spacer(minLength: 0)
                if !coordinator.resolutionHours.isEmpty {
                    ResolutionSparkline(hours: coordinator.resolutionHours)
                }
            }
        }
    }

    struct Count: Identifiable, Equatable {
        let label: String
        let symbol: String
        /// Only for one that asks for something to be done.
        let color: Color?
        let value: Int
        var id: String { label }
    }

    /// Only what there is any of, in the order of the plugin's own sidebar.
    var counts: [Count] {
        var counts = [
            Count(
                label: "open questions", symbol: "questionmark.circle.fill", color: .orange,
                value: coordinator.openQuestions)
        ]
        if let metrics = coordinator.metrics {
            counts += [
                Count(
                    label: "open pull requests", symbol: "arrow.triangle.pull", color: nil,
                    value: metrics.open),
                Count(
                    label: "draft pull requests", symbol: "circle.dashed", color: nil,
                    value: metrics.draft),
                Count(
                    label: "failing pull requests", symbol: "xmark", color: .red,
                    value: metrics.failing),
                Count(
                    label: "open issues", symbol: "smallcircle.filled.circle", color: nil,
                    value: metrics.issues),
            ]
        }
        if let pulls = coordinator.archivedPulls {
            counts += [
                Count(
                    label: "linked pull requests open", symbol: "arrow.triangle.pull",
                    color: nil, value: pulls.open),
                Count(
                    label: "linked pull requests in draft", symbol: "circle.dashed",
                    color: nil, value: pulls.draft),
                Count(
                    label: "linked pull requests merged", symbol: "arrow.triangle.merge",
                    color: nil, value: pulls.merged),
                Count(
                    label: "linked pull requests closed", symbol: "xmark.circle", color: nil,
                    value: pulls.closed),
            ]
        }
        if let workers = coordinator.archivedWorkers {
            counts.append(
                Count(
                    label: "workers archived", symbol: "archivebox", color: nil,
                    value: workers))
        }
        return counts.filter { $0.value > 0 }
    }
}

private struct CountLabel: View {
    let count: CoordinatorFigures.Count

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: count.symbol)
                // The triangles are drawn much smaller than the circles.
                .imageScale(count.symbol.hasPrefix("arrow") ? .medium : .small)
            Text(count.value, format: .number).monospacedDigit()
        }
        .font(.footnote)
        .readableForeground(count.color)
        .lineLimit(1)
        .fixedSize()
        .accessibilityElement()
        .accessibilityLabel("\(count.value) \(count.label)")
    }
}

/// As many views beside each other as fit, and the others below them.
struct WrappingRow: Layout {
    let spacing: CGFloat
    let lineSpacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        place(subviews, within: proposal.width ?? .infinity).size
    }

    func placeSubviews(
        in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
    ) {
        let origins = place(subviews, within: bounds.width).origins
        for (subview, origin) in zip(subviews, origins) {
            subview.place(
                at: CGPoint(x: bounds.minX + origin.x, y: bounds.minY + origin.y),
                proposal: .unspecified)
        }
    }

    private func place(
        _ subviews: Subviews, within width: CGFloat
    ) -> (origins: [CGPoint], size: CGSize) {
        var origins: [CGPoint] = []
        var size = CGSize.zero
        var x: CGFloat = 0
        var y: CGFloat = 0
        for subview in subviews {
            let item = subview.sizeThatFits(.unspecified)
            // Half a point, for what rounding adds.
            if x > 0, x + item.width > width + 0.5 {
                x = 0
                y = size.height + lineSpacing
            }
            origins.append(CGPoint(x: x, y: y))
            size.width = max(size.width, x + item.width)
            size.height = max(size.height, y + item.height)
            x += item.width + spacing
        }
        return (origins, size)
    }
}

/// Two weeks of how long work took to resolve, on the same scale for every
/// project so that rows compare at a glance.
struct ResolutionSparkline: View {
    let hours: [Double?]
    @ScaledMetric(relativeTo: .caption) private var width = 56.0
    @ScaledMetric(relativeTo: .caption) private var height = 14.0

    private static let slow = 1.0
    private static let stalled = 24.0

    var body: some View {
        Canvas { context, size in
            // Above it, work took longer than a day.
            let day = Self.position(Self.stalled) * size.height
            context.stroke(
                Path { path in
                    path.move(to: CGPoint(x: 0, y: day))
                    path.addLine(to: CGPoint(x: size.width, y: day))
                }, with: .style(.quaternary), style: StrokeStyle(lineWidth: 0.5, dash: [1, 2]))
            // On other days nothing was resolved.
            let points = points(in: size).compactMap { $0 }
            guard let last = points.last, let latest = hours.compactMap({ $0 }).last else { return }
            let stalled = Self.position(Self.stalled)
            let slow = Self.position(Self.slow)
            context.stroke(
                Path { $0.addLines(points) },
                with: .linearGradient(
                    Gradient(stops: [
                        .init(color: .red, location: stalled), .init(color: .orange, location: stalled),
                        .init(color: .orange, location: slow), .init(color: .secondary, location: slow),
                    ]), startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)),
                style: StrokeStyle(lineWidth: 1.2, lineJoin: .round))
            let radius = 1.75
            context.fill(
                Path(
                    ellipseIn: CGRect(
                        x: last.x - radius, y: last.y - radius, width: radius * 2,
                        height: radius * 2)),
                with: .color(Self.color(latest)))
        }
        .frame(width: width, height: height)
        .accessibilityElement()
        .accessibilityLabel(label)
    }

    private func points(in size: CGSize) -> [CGPoint?] {
        let step = hours.count > 1 ? (size.width - 4) / Double(hours.count - 1) : 0
        return hours.enumerated().map { index, value in
            value.map { CGPoint(x: 2 + Double(index) * step, y: Self.position($0) * size.height) }
        }
    }

    /// From the top, on a log scale from 100 hours down to a tenth of one.
    nonisolated static func position(_ hours: Double) -> Double {
        let share = (log10(min(100, max(0.1, hours))) + 1) / 3
        return 0.93 - share * 0.86
    }

    private static func color(_ hours: Double) -> Color {
        hours > stalled ? .red : hours > slow ? .orange : .primary
    }

    private var label: String {
        guard let last = hours.compactMap({ $0 }).last else { return "Nothing resolved in 14 days" }
        let time = Duration.seconds(last * 3600).formatted(
            .units(allowed: [.days, .hours, .minutes], width: .wide, maximumUnitCount: 1))
        return "Median time to resolution: \(time)"
    }
}
