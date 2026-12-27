import SwiftUI

/// Where the pictures of an open header go: one large, the others in thirds of its
/// width, with hairlines between them.
enum Tiles {
    static let gap = 2.0
    static let most = 6

    /// How high they'd like to be. With less they're as wide, and lower.
    static func height(_ count: Int, width: Double) -> Double {
        let third = (width - 2 * gap) / 3
        return switch count {
        case ...0: width * 0.74
        case 1: width * 0.72
        case 2, 3: 2 * third + gap
        default: width
        }
    }

    static func frames(_ count: Int, in size: CGSize) -> [CGRect] {
        let count = min(count, most)
        guard size.width > size.height * flat, count > 2 else { return mosaic(count, in: size) }
        // Where it's much wider than high, a large one and rows of others beside it.
        let large = CGRect(x: 0, y: 0, width: (size.width * 0.4).rounded(), height: size.height)
        let far = large.maxX + gap
        let rest = count - 1
        let rows = rest < 4 ? [rest] : [rest / 2, rest - rest / 2]
        let height = (size.height - gap * Double(rows.count - 1)) / Double(rows.count)
        return [large]
            + rows.enumerated().flatMap { row, columns in
                let width = (size.width - far - gap * Double(columns - 1)) / Double(columns)
                return (0..<columns).map {
                    CGRect(
                        x: far + Double($0) * (width + gap), y: Double(row) * (height + gap),
                        width: width, height: height)
                }
            }
    }

    private static let flat = 1.9

    private static func mosaic(_ count: Int, in size: CGSize) -> [CGRect] {
        let column = (size.width - 2 * gap) / 3
        let rows = count > 3 ? 3.0 : 2
        let row = (size.height - (rows - 1) * gap) / rows
        let (far, below) = (2 * (column + gap), 2 * (row + gap))
        let (wide, tall) = (2 * column + gap, 2 * row + gap)
        func frame(_ x: Double, _ y: Double, _ width: Double, _ height: Double) -> CGRect {
            CGRect(x: x, y: y, width: width, height: height)
        }
        let first = frame(0, 0, wide, tall)
        let beside = [frame(far, 0, column, row), frame(far, row + gap, column, row)]
        switch count {
        case ...0: return []
        case 1: return [CGRect(origin: .zero, size: size)]
        case 2: return [first, frame(far, 0, column, tall)]
        case 3: return [first] + beside
        case 4: return [first] + beside + [frame(0, below, size.width, row)]
        case 5: return [first] + beside + [frame(0, below, wide, row), frame(far, below, column, row)]
        default:
            return [first] + beside
                + (0..<3).map { frame(Double($0) * (column + gap), below, column, row) }
        }
    }
}

/// The hills a thread without pictures has: high where it worked much.
struct Hills: View {
    let turns: Cover.Turns?
    let colours: SkyColours
    var hasRidges = true

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [colours.skyAbove, colours.skyBelow].map { $0.resolve(in: environment) },
                startPoint: .top, endPoint: .bottom)
            if hasRidges {
                ForEach(Array(Self.layers.enumerated()), id: \.offset) { index, layer in
                    Ridge(points: Self.heights(turns, layer)).fill(colours.hills[index])
                }
            }
        }
        .accessibilityHidden(true)
    }

    @Environment(\.self) private var environment

    struct Layer {
        /// How far it's moved sideways and how much it's smoothed.
        let shift: Double
        let rise: Double
        let foot: Double
    }

    static let layers = [
        Layer(shift: 0, rise: 0.62, foot: 0.26), Layer(shift: 2.2, rise: 0.46, foot: 0.14),
        Layer(shift: 0.8, rise: 0.30, foot: 0.02),
    ]
    private static let steps = 26

    /// From the left edge to the right, as shares of the height.
    static func heights(_ turns: Cover.Turns?, _ layer: Layer) -> [Double] {
        let counts = turns?.counts.nonEmptyCounts ?? [1]
        let last = Double(max(1, counts.count - 1))
        var heights = Array(repeating: 0.0, count: steps)
        for (index, count) in counts.enumerated() where count > 0 {
            // One alone stands in the middle.
            let place = counts.count == 1 ? 0.5 : Double(index) / last
            let centre = place * Double(steps - 3) + 1 + layer.shift
            for step in heights.indices {
                let distance = Double(step) - centre
                heights[step] += exp(-distance * distance / (1.3 + layer.shift)) * (1 + count).squareRoot()
            }
        }
        let highest = max(heights.max() ?? 0, .leastNonzeroMagnitude)
        return heights.map { layer.foot + layer.rise * ($0 / highest).squareRoot() }
    }

    private struct Ridge: Shape {
        let points: [Double]

        func path(in rect: CGRect) -> Path {
            let step = rect.width / Double(points.count - 1)
            return Path(
                through: points.enumerated().map {
                    CGPoint(x: rect.minX + Double($0) * step, y: rect.maxY - $1 * rect.height)
                }
            ).closed(at: rect.maxY)
        }
    }
}

extension [Double] {
    fileprivate var nonEmptyCounts: [Double]? { contains { $0 > 0 } ? self : nil }
}
