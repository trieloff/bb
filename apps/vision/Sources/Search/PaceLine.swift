import SwiftUI

/// Two weeks as one line, a value for each day, that ends in a dot.
struct PaceLine: View {
    let pace: Pace
    let shade: Shade
    let width: Double

    @Environment(\.colorScheme) private var scheme

    var body: some View {
        GeometryReader { place in
            let size = CGSize(width: max(0, place.size.width - 4), height: max(0, place.size.height - 3))
            let points = pace.points(in: size)
            let line = Path(through: points)
            line.closed(at: place.size.height)
                .fill(
                    LinearGradient(
                        colors: [shade.opacity(0.33), shade.opacity(0.026)].map { $0.color(in: scheme) },
                        startPoint: .top, endPoint: .bottom))
            line.stroke(shade, style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
            if let end = points.last {
                Circle().fill(Shade.softWords).frame(width: 7).position(end)
            }
        }
        .accessibilityHidden(true)
    }
}

extension Pace {
    /// Where a value lies, from 0 at the top to 1. From six minutes to four days
    /// is a long way, so each step up is ten times as long.
    static func height(of hours: Double) -> Double {
        0.93 - (log10(min(100, max(0.1, hours))) + 1) / 3 * 0.86
    }

    fileprivate func points(in size: CGSize) -> [CGPoint] {
        guard hours.count > 1 else { return [] }
        let step = size.width / Double(hours.count - 1)
        return hours.enumerated().compactMap { day, value in
            value.map { CGPoint(x: Double(day) * step, y: Self.height(of: $0) * size.height) }
        }
    }
}

extension Path {
    /// How steep a curve is at each of the points it goes through. At a peak or a hollow
    /// it's level, so it never swings past them.
    private static func turns(through points: [CGPoint]) -> [Double] {
        let slopes = zip(points, points.dropFirst()).map { ($1.y - $0.y) / ($1.x - $0.x) }
        return [slopes.first ?? 0]
            + zip(slopes, slopes.dropFirst()).map { $0 * $1 > 0 ? 2 * $0 * $1 / ($0 + $1) : 0 }
            + [slopes.last ?? 0]
    }

    /// In thirds of the way, a curve goes to the right as evenly as time.
    private mutating func addCurve(from: CGPoint, to: CGPoint, _ leaving: Double, _ arriving: Double) {
        let third = (to.x - from.x) / 3
        addCurve(
            to: to, control1: CGPoint(x: from.x + third, y: from.y + leaving * third),
            control2: CGPoint(x: to.x - third, y: to.y - arriving * third))
    }

    /// A smooth curve through points from left to right.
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
}
