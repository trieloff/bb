import SwiftUI
import WidgetKit

/// The water for where there's little room, or little may be sent: how high it stood at some
/// moments of the week, in layers by how long things are open in all. `push/` makes the same
/// on the Mac.
struct WaterLayers: Hashable, Sendable {
    static let count = 6
    /// Evenly spaced in `WaterTime`, the last of them now.
    static let moments = 64
    private static let shortest = 60.0
    private static let longest = 84.0 * 24 * 60

    /// A moment after the other, how high the top of each layer stands, where 255 is as high
    /// as the water ever was. What's open the longest is the last, at the bottom.
    let bytes: Data

    init?(bytes: Data?) {
        guard let bytes, bytes.count >= 2 * Self.count, bytes.count.isMultiple(of: Self.count) else {
            return nil
        }
        self.bytes = bytes
    }

    /// Nil if nothing was open all week.
    init?(_ water: Water, of coordinator: String? = nil, at date: Date) {
        self.init(
            coordinator.map(water.of) ?? water.lines, at: water.minutes(at: date))
    }

    init?(_ lines: [Water.Line], at now: Double) {
        let time = WaterTime(now: now, end: 1)
        let edges = (0..<Self.moments).map { moment in
            time.time(at: max(0, Double(moment) - 0.5) / Double(Self.moments - 1))
        }
        var open = [Double](repeating: 0, count: Self.moments * Self.count)
        for line in lines where line.closed > time.from && line.opened <= now {
            let layer = Self.layer(of: min(line.closed, now) - line.opened)
            for moment in 0..<(Self.moments - 1) {
                let (from, to) = (edges[moment], edges[moment + 1])
                let share = min(to, line.closed) - max(from, line.opened)
                if share > 0 { open[moment * Self.count + layer] += share / (to - from) }
            }
            if line.isOpen(at: now) { open[(Self.moments - 1) * Self.count + layer] += 1 }
        }
        for moment in 0..<Self.moments {
            for layer in (0..<(Self.count - 1)).reversed() {
                open[moment * Self.count + layer] += open[moment * Self.count + layer + 1]
            }
        }
        guard let most = open.max(), most > 0 else { return nil }
        bytes = Data(open.map { UInt8(($0 / most * 255).rounded()) })
    }

    private static func layer(of minutes: Double) -> Int {
        let step = log(longest / shortest) / Double(count)
        return min(count - 1, max(0, Int(log(max(minutes, shortest) / shortest) / step)))
    }

    /// Where a layer's colour is in a `WaterTint`.
    static func place(of layer: Int) -> Double { (Double(layer) + 0.5) / Double(count) }

    /// How strong a layer is where there are no colours. The longest open are the strongest.
    static func strength(of layer: Int) -> Double { 0.3 + 0.7 * Double(layer) / Double(count - 1) }

    /// How high a layer's top stands, in so many moments.
    func levels(of layer: Int, in count: Int) -> [Double] {
        let all = stride(from: bytes.startIndex + layer, to: bytes.endIndex, by: Self.count).map {
            Double(bytes[$0]) / 255
        }
        guard count > 1, count < all.count else { return all }
        let step = Double(all.count - 1) / Double(count - 1)
        return (0..<count).map { moment in
            // Now is now, and not what was before.
            guard moment < count - 1 else { return all[all.count - 1] }
            let place = Double(moment) * step
            let near = max(0, Int((place - step / 2).rounded()))...Int((place + step / 2).rounded())
            return near.reduce(0) { $0 + all[min($1, all.count - 1)] } / Double(near.count)
        }
    }
}

/// All that's said of the water outside of the app.
struct WaterNews: Hashable, Sendable {
    let layers: WaterLayers
    /// How much is open in all.
    let backlog: Int

    init?(_ water: Water, at date: Date) {
        guard let layers = WaterLayers(water, at: date) else { return nil }
        self.layers = layers
        backlog = water.open(at: date)
    }
}

/// A smooth line through evenly spaced values that never goes beyond them.
struct WaterCurve {
    private let values: [Double]
    private let slopes: [Double]

    init(_ values: [Double]) {
        self.values = values
        let steps = zip(values, values.dropFirst()).map { $1 - $0 }
        guard let first = steps.first, let last = steps.last else {
            slopes = values.map { _ in 0 }
            return
        }
        var slopes = [first] + zip(steps, steps.dropFirst()).map { $0 * $1 <= 0 ? 0 : ($0 + $1) / 2 } + [last]
        for (index, step) in steps.enumerated() {
            guard step != 0 else {
                (slopes[index], slopes[index + 1]) = (0, 0)
                continue
            }
            let (from, to) = (slopes[index] / step, slopes[index + 1] / step)
            let steep = (from * from + to * to).squareRoot()
            if steep > 3 {
                (slopes[index], slopes[index + 1]) = (3 / steep * from * step, 3 / steep * to * step)
            }
        }
        self.slopes = slopes
    }

    /// From 0 at the first to 1 at the last.
    func value(at place: Double) -> Double {
        guard values.count > 1 else { return values.first ?? 0 }
        let along = min(1, max(0, place)) * Double(values.count - 1)
        let index = min(values.count - 2, Int(along))
        let t = along - Double(index)
        let (t2, t3) = (t * t, t * t * t)
        return values[index] * (2 * t3 - 3 * t2 + 1) + slopes[index] * (t3 - 2 * t2 + t)
            + values[index + 1] * (3 * t2 - 2 * t3) + slopes[index + 1] * (t3 - t2)
    }

    /// All below the line, up to `end`, and on from there as it is then.
    func area(in size: CGSize, until end: Double) -> Path {
        Path { path in
            let step = end / Double(max(1, values.count - 1))
            func y(_ value: Double) -> Double { size.height - value * (size.height - 1) }
            path.move(to: CGPoint(x: 0, y: size.height))
            path.addLine(to: CGPoint(x: 0, y: y(values.first ?? 0)))
            for index in values.indices.dropLast() {
                let x = Double(index) * step
                path.addCurve(
                    to: CGPoint(x: x + step, y: y(values[index + 1])),
                    control1: CGPoint(x: x + step / 3, y: y(values[index] + slopes[index] / 3)),
                    control2: CGPoint(
                        x: x + step * 2 / 3, y: y(values[index + 1] - slopes[index + 1] / 3)))
            }
            path.addLine(to: CGPoint(x: size.width, y: y(values.last ?? 0)))
            path.addLine(to: CGPoint(x: size.width, y: size.height))
            path.closeSubpath()
        }
    }
}

extension WaterTint {
    fileprivate func color(ofLayer layer: Int) -> Color {
        let color = color(at: WaterLayers.place(of: layer))
        return Color(.sRGB, red: Double(color.x), green: Double(color.y), blue: Double(color.z))
    }
}

/// The week's water in layers, from edge to edge and up from the foot of its place.
struct LayeredWater: View {
    let layers: WaterLayers
    /// Instead of the one for the ground it's usually on.
    var tint: WaterTint?
    /// How far now is from the right edge.
    var tail = 18.0
    /// In place of all colours, on a ground that has one.
    var only: Shade?

    @Environment(\.colorScheme) private var scheme
    @Environment(\.widgetRenderingMode) private var mode

    var body: some View {
        // The widgets quit over a `GeometryReader` when iOS asks them for more sizes than it
        // shows.
        Canvas { context, size in
            guard size.width.isFinite, size.height.isFinite, size.width > 4, size.height > 4 else { return }
            let tint = tint ?? WaterTint(in: scheme)
            // As small as a sign, only the way it goes can be seen.
            let moments = size.width < 50 ? 17 : size.width < 110 ? 33 : WaterLayers.moments
            let areas = (0..<WaterLayers.count).map { layer in
                WaterCurve(layers.levels(of: layer, in: moments)).area(
                    in: size, until: max(1, size.width - min(tail, size.width * 0.08)))
            }
            for (layer, area) in areas.enumerated() {
                guard mode != .fullColor || only != nil else {
                    context.fill(area, with: .color(tint.color(ofLayer: layer)))
                    continue
                }
                // Where the system paints, the layers differ by their strength, and one may
                // not show through another.
                var context = context
                if layer + 1 < areas.count { context.clip(to: areas[layer + 1], options: .inverse) }
                let ink = (only ?? Shade(.white)).opacity(WaterLayers.strength(of: layer))
                context.fill(area, with: .color(ink.color(in: scheme)))
            }
        }
        .accessibilityHidden(true)
    }
}

/// The week's water once around: a week ago is at the top, and now arrives there again. The
/// longest open lie inside, and the ring is as wide as there was work.
struct WaterRing: View {
    let layers: WaterLayers
    /// Of the ring where it's widest.
    let width: Double
    /// In place of all colours.
    var only: Shade?

    @Environment(\.colorScheme) private var scheme
    @Environment(\.widgetRenderingMode) private var mode

    var body: some View {
        Canvas { context, size in
            let outer = min(size.width, size.height) / 2
            guard outer.isFinite, outer > width else { return }
            let centre = CGPoint(x: size.width / 2, y: size.height / 2)
            let course = RingCourse(layers, inner: outer - width, outer: outer)
            for layer in 0..<WaterLayers.count {
                let isPlain = only != nil || mode != .fullColor
                let color =
                    isPlain
                    ? (only ?? Shade(.white)).opacity(WaterLayers.strength(of: layer)).color(in: scheme)
                    : WaterTint.bright.color(ofLayer: layer)
                context.fill(
                    course.band(of: layer, isAlone: isPlain, around: centre), with: .color(color))
            }
        }
        .mask {
            // What's open goes on past now, as at the right edge of the other water.
            AngularGradient(
                stops: [
                    .init(color: .black, location: RingCourse.now / 360),
                    .init(color: .clear, location: RingCourse.end / 360),
                ], center: .center, startAngle: .degrees(-90), endAngle: .degrees(270))
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }
}

/// How far out each layer goes, all around.
struct RingCourse {
    /// In degrees from the top.
    static let start = 4.0
    static let now = 340.0
    static let end = 356.0
    private static let step = 2.0
    /// Steps look like teeth on a ring, so it's smoother than the other water.
    private static let calm = 12.0

    let inner: Double
    /// Layer by layer, at every step from `start` to `end`.
    let radii: [[Double]]

    init(_ layers: WaterLayers, inner: Double, outer: Double) {
        self.inner = inner
        let reach = stride(from: -Self.calm, through: Self.calm, by: Self.step).map { away in
            (away: away, weight: exp(-away * away / 50))
        }
        let weight = reach.reduce(0) { $0 + $1.weight }
        let levels = (0..<WaterLayers.count).map { layer in
            let curve = WaterCurve(layers.levels(of: layer, in: WaterLayers.moments))
            return stride(from: Self.start, through: Self.end, by: Self.step).map { angle in
                reach.reduce(0) { sum, near in
                    let place = (angle + near.away - Self.start) / (Self.now - Self.start)
                    return sum + near.weight * curve.value(at: place)
                } / weight
            }
        }
        let most = max(levels[0].max() ?? 0, 0.001)
        radii = levels.map { $0.map { inner + $0 / most * (outer - inner) } }
    }

    /// A layer, with those below it unless it's alone.
    func band(of layer: Int, isAlone: Bool, around centre: CGPoint) -> Path {
        func point(_ radius: Double, _ index: Int) -> CGPoint {
            let angle = (Self.start + Double(index) * Self.step) * .pi / 180
            return CGPoint(x: centre.x + radius * sin(angle), y: centre.y - radius * cos(angle))
        }
        let outside = radii[layer].enumerated().map { point($0.element, $0.offset) }
        let inside = radii[layer].indices.reversed().map { index in
            point(isAlone && layer + 1 < radii.count ? radii[layer + 1][index] : inner, index)
        }
        return Path { path in
            path.addLines(outside + inside)
            path.closeSubpath()
        }
    }
}
