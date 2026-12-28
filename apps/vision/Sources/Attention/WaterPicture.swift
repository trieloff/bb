import CoreGraphics
import Foundation
import SwiftUI

/// The colours of the lines, by how long each was open: from an hour, which is light and
/// clear, to twelve weeks, dark as wine.
enum WaterTint: Hashable, Sendable {
    case light, dark
    /// Where all behind it is black, or glass, and even the darkest has to be seen.
    case bright
    /// One coordinator's, in its colour: on a ground of that colour, the others would clash.
    case own(hue: Int, on: Ground)

    enum Ground: Hashable, Sendable {
        case light, dark
        /// Half light. What's new is lighter than it, and what's old darker. Few lines are as
        /// light as the ground itself, since they couldn't be seen.
        case card, darkCard
    }

    typealias Bytes = SIMD3<Float>

    init(in scheme: ColorScheme) {
        #if os(visionOS) || os(watchOS)
            self = .bright
        #else
            self = scheme == .dark ? .dark : .light
        #endif
    }

    /// From 0 for an hour or less to 1 for twelve weeks or more.
    static func place(of minutes: Double) -> Double {
        min(1, max(0, log(max(1, minutes) / 60) / log(84 * 24)))
    }

    private struct Stop {
        let place, lightness, chroma, hue: Double
        init(_ place: Double, _ lightness: Double, _ chroma: Double, _ hue: Double) {
            (self.place, self.lightness, self.chroma, self.hue) = (place, lightness, chroma, hue)
        }
    }

    private var stops: [Stop] {
        switch self {
        case .light:
            [
                Stop(0, 0.80, 0.12, 205), Stop(0.24, 0.70, 0.14, 230), Stop(0.42, 0.55, 0.175, 262),
                Stop(0.57, 0.46, 0.175, 286), Stop(0.7, 0.40, 0.16, 314), Stop(0.86, 0.33, 0.13, 342),
                Stop(1, 0.25, 0.085, 368),
            ]
        case .dark:
            [
                Stop(0, 0.86, 0.11, 200), Stop(0.24, 0.75, 0.14, 228), Stop(0.42, 0.61, 0.17, 260),
                Stop(0.57, 0.54, 0.17, 286), Stop(0.7, 0.48, 0.16, 314), Stop(0.86, 0.42, 0.14, 342),
                Stop(1, 0.35, 0.10, 368),
            ]
        case .bright:
            [
                Stop(0, 0.87, 0.11, 200), Stop(0.24, 0.77, 0.14, 228), Stop(0.42, 0.65, 0.17, 260),
                Stop(0.57, 0.60, 0.18, 286), Stop(0.7, 0.56, 0.18, 314), Stop(0.86, 0.525, 0.175, 342),
                Stop(1, 0.49, 0.155, 368),
            ]
        case .own(let hue, let ground):
            ground.steps.map { Stop($0, $1, $2, Double(hue)) }
        }
    }

    /// Red, green and blue in sRGB, from 0 to 1.
    func color(at place: Double, lighter: Double = 0) -> Bytes {
        let stops = stops
        let next = max(1, stops.firstIndex { $0.place >= place } ?? stops.count - 1)
        let (a, b) = (stops[next - 1], stops[next])
        let share = min(1, max(0, (place - a.place) / (b.place - a.place)))
        func mix(_ part: KeyPath<Stop, Double>) -> Double {
            a[keyPath: part] + (b[keyPath: part] - a[keyPath: part]) * share
        }
        return Self.shown(mix(\.lightness) + lighter, mix(\.chroma), mix(\.hue))
    }

    /// From OKLCH, as strong as a screen can show it.
    private static func shown(_ lightness: Double, _ chroma: Double, _ hue: Double) -> Bytes {
        var chroma = chroma
        var parts = linear(lightness, chroma, hue)
        while chroma > 0.001, parts.min() < -0.0005 || parts.max() > 1.0005 {
            chroma *= 0.97
            parts = linear(lightness, chroma, hue)
        }
        func encoded(_ value: Double) -> Float {
            let value = min(1, max(0, value))
            return Float(value <= 0.0031308 ? value * 12.92 : 1.055 * pow(value, 1 / 2.4) - 0.055)
        }
        return Bytes(encoded(parts.x), encoded(parts.y), encoded(parts.z))
    }

    private static func linear(_ lightness: Double, _ chroma: Double, _ hue: Double) -> SIMD3<Double> {
        let a = chroma * cos(hue * .pi / 180)
        let b = chroma * sin(hue * .pi / 180)
        let l = pow(lightness + 0.3963377774 * a + 0.2158037573 * b, 3)
        let m = pow(lightness - 0.1055613458 * a - 0.0638541728 * b, 3)
        let s = pow(lightness - 0.0894841775 * a - 1.2914855480 * b, 3)
        return SIMD3(
            4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s,
            -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s,
            -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s)
    }

    /// For what isn't counted yet, between these two.
    fileprivate var greys: (Bytes, Bytes) {
        self == .light
            ? (Bytes(206, 206, 214) / 255, Bytes(176, 176, 188) / 255)
            : (Bytes(46, 46, 51) / 255, Bytes(70, 70, 77) / 255)
    }

    /// The colours for many lines. Neighbours differ a little, so that one sees them.
    fileprivate struct Palette {
        static let places = 96
        static let grains = 5
        private let colors: [Bytes]

        init(_ tint: WaterTint) {
            colors = (0..<Self.places * Self.grains).map { index in
                let place = Double(index / Self.grains) / Double(Self.places - 1)
                let grain = Double(index % Self.grains) / Double(Self.grains - 1) * 2 - 1
                return tint.color(at: place, lighter: grain * 0.03)
            }
        }

        func color(after minutes: Double, grain: Int) -> Bytes {
            let place = Int((WaterTint.place(of: minutes) * Double(Self.places - 1)).rounded())
            return colors[place * Self.grains + grain]
        }
    }
}

extension WaterTint.Ground {
    /// Place, lightness and chroma.
    fileprivate var steps: [(Double, Double, Double)] {
        switch self {
        case .light:
            [(0, 0.84, 0.075), (0.3, 0.72, 0.10), (0.6, 0.57, 0.11), (1, 0.33, 0.08)]
        case .dark:
            [(0, 0.90, 0.055), (0.3, 0.80, 0.08), (0.6, 0.69, 0.10), (1, 0.54, 0.10)]
        case .card:
            [(0, 0.91, 0.055), (0.3, 0.81, 0.08), (0.68, 0.63, 0.10), (0.76, 0.39, 0.09), (1, 0.30, 0.07)]
        case .darkCard:
            [(0, 0.86, 0.06), (0.3, 0.74, 0.085), (0.68, 0.54, 0.095), (0.76, 0.29, 0.07), (1, 0.22, 0.05)]
        }
    }
}

/// How high some lines are together.
enum WaterHeight: Sendable {
    /// Twice as many are twice as high.
    case even(most: Double)
    /// For several waters side by side: a small one can still be seen beside a large one.
    case root(most: Double)

    /// From 0 to 1.
    func share(of lines: Double) -> Double {
        switch self {
        case .even(let most): lines / max(1, most)
        case .root(let most): (lines / max(1, most)).squareRoot()
        }
    }
}

/// Draws lines into a picture, away from the main thread: there can be thousands.
struct WaterPainter: Sendable {
    /// In points. What's open goes on past now to the right edge, and fades.
    var size: CGSize
    var scale = 3.0
    var time: WaterTime
    /// How far to the right the picture begins.
    var inset = 0.0
    var height: WaterHeight
    var tint: WaterTint
    /// Whether what's open fades past now.
    var fades = true
    /// Over how many points a line begins and ends.
    var soft = 5.0

    private struct Stroke {
        let from, to: Double
        let color: WaterTint.Bytes
    }

    private static func ramp(_ value: Double) -> Double {
        value <= 0 ? 0 : value >= 1 ? 1 : value * value * (3 - 2 * value)
    }

    /// - Parameters:
    ///   - lines: the lowest first.
    ///   - isGrey: without the colours.
    func picture(of lines: [Water.Line], isGrey: Bool = false) -> CGImage? {
        let width = Int((size.width * scale).rounded())
        let height = Int((size.height * scale).rounded())
        guard width > 0, height > 0 else { return nil }
        let strokes = strokes(for: lines, isGrey: isGrey)
        let starts = strokes.indices.sorted { strokes[$0].from < strokes[$1].from }
        let soft = soft * scale
        let now = (time.end - inset) * scale
        let past = max(1, Double(width) - now)
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        var column = [SIMD4<Float>](repeating: .zero, count: height)
        var open: [Int] = []
        var next = 0
        for x in 0..<width {
            let middle = Double(x) + 0.5
            while next < starts.count, strokes[starts[next]].from - soft / 2 < middle {
                open.insert(starts[next], at: Self.place(of: starts[next], in: open))
                next += 1
            }
            open.removeAll { strokes[$0].to + soft / 2 <= middle }
            guard !open.isEmpty else { continue }
            var level = 0.0
            var bottom = 0.0
            var highest = 0
            for index in open {
                let stroke = strokes[index]
                let share =
                    Self.ramp((middle - stroke.from) / soft + 0.5)
                    - Self.ramp((middle - stroke.to) / soft + 0.5)
                guard share > 0 else { continue }
                level += share
                let top = min(Double(height), self.height.share(of: level) * Double(height))
                var row = Int(bottom)
                while Double(row) < top, row < height {
                    let part = Float(min(top, Double(row + 1)) - max(bottom, Double(row)))
                    column[row] += SIMD4(stroke.color * part, part)
                    row += 1
                }
                highest = max(highest, row)
                bottom = top
            }
            let strength = fades && middle > now ? Float(1 - Self.ramp((middle - now) / past)) : 1
            for row in 0..<highest {
                let color = column[row] * strength * 255
                let place = ((height - 1 - row) * width + x) * 4
                for part in 0..<4 { pixels[place + part] = UInt8(min(255, max(0, color[part]))) }
                column[row] = .zero
            }
        }
        return Self.image(pixels, width: width, height: height)
    }

    private static func place(of index: Int, in open: [Int]) -> Int {
        var (low, high) = (0, open.count)
        while low < high {
            let middle = (low + high) / 2
            if open[middle] < index { low = middle + 1 } else { high = middle }
        }
        return low
    }

    private func strokes(for lines: [Water.Line], isGrey: Bool) -> [Stroke] {
        let palette = isGrey ? nil : WaterTint.Palette(tint)
        let greys = tint.greys
        var last = (opened: -Double.infinity, twins: UInt32(0))
        return lines.compactMap { line in
            let to = line.closed.isFinite ? (time.x(line.closed) - inset) * scale : .infinity
            let from = (time.x(line.opened) - inset) * scale
            guard line.opened <= time.now, to > -soft * scale, from < size.width * scale else { return nil }
            last = (line.opened, line.opened == last.opened ? last.twins + 1 : 0)
            // The same for a line whenever it's drawn.
            let seed = UInt32(truncatingIfNeeded: Int(line.opened) &* 31 &+ line.group) &+ last.twins
            let grain = Int((seed &* 2_654_435_761) >> 16) % WaterTint.Palette.grains
            let color =
                palette?.color(after: min(line.closed, time.now) - line.opened, grain: grain)
                ?? greys.0 + (greys.1 - greys.0) * (0.1 + 0.2 * Float(grain))
            return Stroke(from: from, to: line.closed <= time.now ? to : .infinity, color: color)
        }
    }

    private static func image(_ pixels: [UInt8], width: Int, height: Int) -> CGImage? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
            let data = CGDataProvider(data: Data(pixels) as CFData)
        else { return nil }
        return CGImage(
            width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
            space: space, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: data, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    /// How high the lines of the first coordinators are together, at every few points: one
    /// more coordinator with each row. All are from 0 to 1.
    /// - Parameter owners: whose each line is.
    func levels(of lines: [Water.Line], owners: [Int], among count: Int, every step: Double = 2) -> [[Double]] {
        let places = Int(size.width / step) + 1
        var levels = [[Double]](repeating: [Double](repeating: 0, count: places), count: count + 2)
        for (line, owner) in zip(lines, owners) where line.opened <= time.now {
            let from = time.x(line.opened) - inset
            let to = line.closed <= time.now ? time.x(line.closed) - inset : .infinity
            guard to > -soft, from < size.width + soft else { continue }
            let first = max(0, Int((from - soft) / step))
            let last = min(places - 1, to.isFinite ? Int((to + soft) / step) + 1 : places - 1)
            guard first <= last else { continue }
            for place in first...last {
                let x = Double(place) * step
                levels[owner + 1][place] +=
                    Self.ramp((x - from) / soft + 0.5) - Self.ramp((x - to) / soft + 0.5)
            }
        }
        for row in levels.indices.dropFirst() {
            for place in 0..<places { levels[row][place] += levels[row - 1][place] }
        }
        return levels.map { $0.map { min(1, height.share(of: $0)) } }
    }
}

/// The pull requests that landed, hanging below the water: one cell each in the colour of
/// how long it took, and the more in a while, the longer.
extension WaterPainter {
    func landed(of lines: [Water.Line], every step: Double = 6.7) -> CGImage? {
        let width = Int((size.width * scale).rounded())
        let height = Int((size.height * scale).rounded())
        guard width > 0, height > 0, let space = CGColorSpace(name: CGColorSpace.sRGB),
            let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        let count = max(1, Int((time.end / step).rounded()))
        var cells = [[Double]](repeating: [], count: count)
        for line in lines where line.landed && line.closed > time.from && line.closed <= time.now {
            let place = min(count - 1, max(0, Int(time.x(line.closed) / time.end * Double(count))))
            cells[place].append(line.closed - line.opened)
        }
        let wide = time.end / Double(count)
        // By how much time each has: those further back stand for more of it.
        let rates = cells.enumerated().map { place, times in
            let hours =
                (time.time(at: Double(place + 1) * wide) - time.time(at: Double(place) * wide)) / 60
            return Double(times.count) / max(0.05, hours)
        }
        guard let most = rates.max(), most > 0 else { return nil }
        context.scaleBy(x: scale, y: scale)
        for (place, times) in cells.enumerated() where !times.isEmpty {
            // Even a single one is seen.
            let long = max(1, rates[place] / most * size.height)
            let x = Double(place) * wide - inset
            let shape = CGRect(x: x + 0.6, y: size.height - long, width: wide - 1.2, height: long)
            context.saveGState()
            context.addPath(
                CGPath(
                    roundedRect: shape, cornerWidth: min(1.2, long / 2), cornerHeight: min(1.2, long / 2),
                    transform: nil))
            context.clip()
            for (index, minutes) in times.sorted().enumerated() {
                let color = tint.color(at: WaterTint.place(of: minutes))
                context.setFillColor(
                    red: CGFloat(color.x), green: CGFloat(color.y), blue: CGFloat(color.z), alpha: 1)
                let part = long / Double(times.count)
                context.fill(
                    CGRect(x: shape.minX, y: shape.minY, width: shape.width, height: long - Double(index) * part))
            }
            context.restoreGState()
        }
        return context.makeImage()
    }
}
