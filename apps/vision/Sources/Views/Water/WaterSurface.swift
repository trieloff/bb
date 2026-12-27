import SwiftUI

/// The upper edge of some water at the foot of something: to rest on, to go along and to
/// clip with.
struct WaterSurface: Hashable, Sendable {
    let size: CGSize
    /// How high it is at even steps from edge to edge. Without water it's empty.
    private var levels: [Double]

    private static let step = 2.0

    /// - Parameter most: how high the highest water would be.
    init(of part: WaterPart?, in size: CGSize, most: Double, tail: Double = 20) {
        self.size = size
        guard let part, size.width > Self.step, size.width.isFinite, most > 0 else {
            levels = []
            return
        }
        let cut = WaterCut(part: part, size: CGSize(width: size.width, height: most), tail: tail)
        levels = cut.levels(every: Self.step).map { $0 * most }
    }

    /// The same as low as a share of it.
    func lowered(to share: Double) -> WaterSurface {
        var surface = self
        surface.levels = levels.map { $0 * share }
        return surface
    }

    /// From the top.
    func height(at x: Double) -> Double {
        guard let last = levels.indices.last else { return size.height }
        let place = min(Double(last), max(0, x / Self.step))
        let index = min(last, Int(place))
        let next = min(last, index + 1)
        return size.height - levels[index] - (levels[next] - levels[index]) * (place - Double(index))
    }

    /// Along the surface.
    var line: Path {
        Path { path in
            path.move(to: CGPoint(x: 0, y: height(at: 0)))
            for x in stride(from: Self.step, to: size.width, by: Self.step) {
                path.addLine(to: CGPoint(x: x, y: height(at: x)))
            }
            path.addLine(to: CGPoint(x: size.width, y: height(at: size.width)))
        }
    }

    /// All over the water.
    var above: Path {
        var path = line
        path.addLine(to: CGPoint(x: size.width, y: 0))
        path.addLine(to: .zero)
        path.closeSubpath()
        return path
    }
}

/// A coordinator at work: a green dot where the water is now.
struct WorkDot: View {
    /// Around it, so that it shows on any ground.
    var ring = Shade(.white, dark: .black)
    var shade = Shade(Color(hex: 0x00936F), dark: Color(hex: 0x5AD8B4))

    static let radius = 5.0
    /// From its middle to the edge, for it to be whole.
    static let margin = radius + 8

    var body: some View {
        Circle().fill(shade).frame(width: 2 * Self.radius, height: 2 * Self.radius)
            .padding(2.6)
            .background(ring, in: .circle)
            .accessibilityHidden(true)
    }
}
