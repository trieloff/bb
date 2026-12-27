import SwiftUI

/// The hue that stands for a coordinator wherever it has a ground of its own. In degrees of
/// OKLCH, in which colours of one lightness look as light as each other.
struct CoverHue: Hashable, Sendable {
    let degrees: Double

    /// From its name, until bb-decisions says which one it has.
    init(of coordinator: ThreadSummary) {
        self.init(turn: ThreadTile.hue(of: coordinator.title.withoutCoordinator))
    }

    init(degrees: Double) { self.degrees = degrees }

    /// From a place on the usual colour wheel, on which 0 and 1 are red.
    init(turn: Double) {
        let color = [0, 2.0 / 3, 1.0 / 3].map { shift in
            OKLCH.linear(min(1, max(0, abs((turn + shift).truncatingRemainder(dividingBy: 1) * 6 - 3) - 1)))
        }
        degrees = OKLCH.hue(red: color[0], green: color[1], blue: color[2])
    }
}

/// A colour by how light and how strong it looks.
struct OKLCH: Hashable, Sendable {
    let lightness: Double
    let chroma: Double
    let hue: CoverHue

    /// Its red, green and blue. Where a screen can't show it that strong, it's as strong as it can.
    var components: [Double] {
        var chroma = chroma
        while true {
            let linear = Self.linear(lightness, chroma, hue.degrees * .pi / 180)
            if chroma < 0.001 || linear.allSatisfy({ (-0.0005...1.0005).contains($0) }) {
                return linear.map { value in
                    let value = min(1, max(0, value))
                    return value <= 0.0031308 ? 12.92 * value : 1.055 * pow(value, 1 / 2.4) - 0.055
                }
            }
            chroma *= 0.97
        }
    }

    var color: Color {
        let parts = components
        return Color(.sRGB, red: parts[0], green: parts[1], blue: parts[2])
    }

    private static func linear(_ lightness: Double, _ chroma: Double, _ angle: Double) -> [Double] {
        let (a, b) = (chroma * cos(angle), chroma * sin(angle))
        let l = pow(lightness + 0.3963377774 * a + 0.2158037573 * b, 3)
        let m = pow(lightness - 0.1055613458 * a - 0.0638541728 * b, 3)
        let s = pow(lightness - 0.0894841775 * a - 1.291485548 * b, 3)
        return [
            4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s,
            -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s,
            -0.0041960863 * l - 0.7034186147 * m + 1.707614701 * s,
        ]
    }

    /// Without the curve sRGB has.
    static func linear(_ value: Double) -> Double {
        value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
    }

    fileprivate static func hue(red: Double, green: Double, blue: Double) -> Double {
        let l = cbrt(0.4122214708 * red + 0.5363325363 * green + 0.0514459929 * blue)
        let m = cbrt(0.2119034982 * red + 0.6806995451 * green + 0.1073969566 * blue)
        let s = cbrt(0.0883024619 * red + 0.2817188376 * green + 0.6299787005 * blue)
        let angle = atan2(
            0.0259040371 * l + 0.7827717662 * m - 0.808675766 * s,
            1.9779984951 * l - 2.428592205 * m + 0.4505937099 * s)
        return (angle * 180 / .pi + 360).truncatingRemainder(dividingBy: 360)
    }
}

/// A card's two depths of one hue, parted by its line: the larger the dark part, the longer
/// things take. White is legible on both.
struct CardGround: Equatable, Sendable {
    let above: Shade
    let below: Shade

    init(_ hue: CoverHue, isDarker: Bool = false) {
        func depth(_ light: OKLCH, _ dark: OKLCH, _ glass: OKLCH, _ opacity: Double) -> Shade {
            Shade(light.color, dark: dark.color, glass: glass.color.opacity(opacity))
        }
        func tone(_ lightness: Double, _ chroma: Double) -> OKLCH {
            OKLCH(lightness: lightness, chroma: chroma, hue: hue)
        }
        above =
            isDarker
            ? depth(tone(0.4, 0.09), tone(0.31, 0.065), tone(0.4, 0.075), 0.92)
            : depth(tone(0.5, 0.1), tone(0.4, 0.075), tone(0.54, 0.085), 0.64)
        below =
            isDarker
            ? depth(tone(0.28, 0.065), tone(0.2, 0.045), tone(0.27, 0.06), 0.96)
            : depth(tone(0.37, 0.08), tone(0.29, 0.058), tone(0.4, 0.07), 0.8)
    }
}
