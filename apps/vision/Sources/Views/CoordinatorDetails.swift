import SwiftUI

/// The lines under a coordinator's title: what its project has open, how fast
/// work there is resolved, and the coordinator's own word on how it stands.
struct CoordinatorDetails: View {
    let coordinator: Coordinator

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if !counts.isEmpty || !coordinator.resolutionHours.isEmpty {
                HStack(spacing: 10) {
                    ForEach(counts) { CountLabel(count: $0) }
                    Spacer(minLength: 0)
                    if !coordinator.resolutionHours.isEmpty {
                        ResolutionSparkline(hours: coordinator.resolutionHours)
                    }
                }
            }
            Text(coordinator.headline ?? "No status yet")
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }

    struct Count: Identifiable, Equatable {
        let label: String
        let symbol: String
        /// Nil for one that's neither good nor bad.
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
                    label: "open pull requests", symbol: "arrow.triangle.pull", color: .green,
                    value: metrics.open),
                Count(
                    label: "draft pull requests", symbol: "circle.dashed", color: nil,
                    value: metrics.draft),
                Count(
                    label: "failing pull requests", symbol: "xmark", color: .red,
                    value: metrics.failing),
                Count(
                    label: "open issues", symbol: "smallcircle.filled.circle", color: .green,
                    value: metrics.issues),
            ]
        }
        if let pulls = coordinator.archivedPulls {
            counts += [
                Count(
                    label: "linked pull requests open", symbol: "arrow.triangle.pull",
                    color: .green, value: pulls.open),
                Count(
                    label: "linked pull requests in draft", symbol: "circle.dashed",
                    color: nil, value: pulls.draft),
                Count(
                    label: "linked pull requests merged", symbol: "arrow.triangle.merge",
                    color: .purple, value: pulls.merged),
                Count(
                    label: "linked pull requests closed", symbol: "xmark.circle", color: .red,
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
    let count: CoordinatorDetails.Count

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: count.symbol)
                // The triangles are drawn much smaller than the circles.
                .imageScale(count.symbol.hasPrefix("arrow") ? .medium : .small)
            Text(count.value, format: .number).monospacedDigit()
        }
        .font(.caption.weight(.medium))
        .readableForeground(count.color)
        .lineLimit(1)
        .fixedSize()
        .accessibilityElement()
        .accessibilityLabel("\(count.value) \(count.label)")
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
            for guide in [Self.slow, Self.stalled] {
                let y = Self.position(guide) * size.height
                let line = Path { path in
                    path.move(to: CGPoint(x: 0, y: y))
                    path.addLine(to: CGPoint(x: size.width, y: y))
                }
                context.stroke(
                    line, with: .style(.quaternary),
                    style: StrokeStyle(lineWidth: 0.5, dash: guide == Self.stalled ? [1, 2] : []))
            }
            let points = points(in: size)
            var line = Path()
            for (index, point) in points.enumerated() {
                guard let point else { continue }
                if index > 0, points[index - 1] != nil {
                    line.addLine(to: point)
                } else {
                    line.move(to: point)
                }
            }
            let stalled = Self.position(Self.stalled)
            let slow = Self.position(Self.slow)
            context.stroke(
                line,
                with: .linearGradient(
                    Gradient(stops: [
                        .init(color: .red, location: stalled), .init(color: .orange, location: stalled),
                        .init(color: .orange, location: slow), .init(color: .secondary, location: slow),
                    ]), startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)),
                style: StrokeStyle(lineWidth: 1.2, lineJoin: .round))
            // A day on its own is no line, and the latest is what counts.
            let last = points.lastIndex { $0 != nil }
            for (index, point) in points.enumerated() {
                guard let point, let value = hours[index] else { continue }
                let isAlone =
                    (index == 0 || points[index - 1] == nil)
                    && (index == points.count - 1 || points[index + 1] == nil)
                guard isAlone || index == last else { continue }
                let radius = index == last ? 1.75 : 1
                context.fill(
                    Path(
                        ellipseIn: CGRect(
                            x: point.x - radius, y: point.y - radius, width: radius * 2,
                            height: radius * 2)),
                    with: .color(Self.color(value)))
            }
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
