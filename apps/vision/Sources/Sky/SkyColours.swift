import SwiftUI

/// A thread's colours. Only the hue is the thread's own: how light and how strong each
/// is stays the same, so that words are as legible on one as on any other.
struct SkyColours: Equatable, Sendable {
    /// In OKLCH, from 0 to 359.
    let hue: Int

    init(hue: Int) { self.hue = ((hue % 360) + 360) % 360 }

    /// Behind the messages, and more of it behind the open header and right below the band.
    var ground: Shade { shade((0.970, 0.007), (0.165, 0.014), glass: .clear) }
    var tint: Shade { shade((0.948, 0.017), (0.215, 0.030)) }
    /// Behind what the person wrote.
    var bubble: Shade { shade((0.905, 0.034), (0.315, 0.045), glass: glass(0.55, 0.07, 0.42)) }
    /// Words in the thread's colour.
    var ink: Shade { shade((0.43, 0.085), (0.83, 0.075)) }
    /// The hills, from the furthest to the closest, and what's behind them.
    var hills: [Shade] {
        [
            shade((0.74, 0.085), (0.50, 0.075)), shade((0.64, 0.095), (0.41, 0.07)),
            shade((0.54, 0.09), (0.32, 0.06)),
        ]
    }
    var skyAbove: Shade { shade((0.883, 0.038), (0.287, 0.049)) }
    var skyBelow: Shade { shade((0.818, 0.060), (0.41, 0.07)) }
    /// Right below the band: the ground with most of that colour over it.
    var glow: Shade { shade((0.921, 0.027), (0.278, 0.037), glass: .clear) }
    /// A coordinator's line, which is in the thread's colour while nothing is slow.
    func line(on ground: Shade) -> Course.Tint {
        Course.Tint(quiet: ink, slow: .slowLine, slowest: .slowestLine, work: .going, ring: ground)
    }
    /// The button for what's next, in the colour across from the thread's.
    var main: Shade { shade((0.885, 0.058), (0.92, 0.045), turned: 180) }
    var onMain: Shade { shade((0.27, 0.05), (0.22, 0.03), turned: 180) }

    private typealias Tone = (lightness: Double, chroma: Double)

    private func shade(_ light: Tone, _ dark: Tone, turned: Int = 0, glass: Color? = nil) -> Shade {
        let hue = Double(hue + turned)
        return Shade(
            Color(lightness: light.lightness, chroma: light.chroma, hue: hue),
            dark: Color(lightness: dark.lightness, chroma: dark.chroma, hue: hue), glass: glass)
    }

    private func glass(_ lightness: Double, _ chroma: Double, _ opacity: Double) -> Color {
        Color(lightness: lightness, chroma: chroma, hue: Double(hue)).opacity(opacity)
    }
}

extension EnvironmentValues {
    /// The colours of the thread it's in; nil outside of one.
    @Entry var sky: SkyColours?
}

extension Color {
    /// From OKLCH. A colour a screen can't show keeps its hue and lightness, and is as
    /// strong as it can be.
    init(lightness: Double, chroma: Double, hue: Double) {
        var chroma = chroma
        var parts = Oklab.linear(lightness, chroma, hue)
        while chroma > 0.001, !parts.allSatisfy({ (-0.0005...1.0005).contains($0) }) {
            chroma *= 0.97
            parts = Oklab.linear(lightness, chroma, hue)
        }
        let shown = parts.map { min(1, max(0, $0)) }
        self.init(.sRGBLinear, red: shown[0], green: shown[1], blue: shown[2])
    }
}

/// Björn Ottosson's Oklab, in which colours of one lightness look equally light.
enum Oklab {
    /// Red, green and blue in linear light.
    static func linear(_ lightness: Double, _ chroma: Double, _ hue: Double) -> [Double] {
        let a = chroma * cos(hue * .pi / 180)
        let b = chroma * sin(hue * .pi / 180)
        let l = pow(lightness + 0.3963377774 * a + 0.2158037573 * b, 3)
        let m = pow(lightness - 0.1055613458 * a - 0.0638541728 * b, 3)
        let s = pow(lightness - 0.0894841775 * a - 1.2914855480 * b, 3)
        return [
            4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s,
            -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s,
            -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s,
        ]
    }

    /// The hue of a colour in sRGB, from 0 to 359.
    static func hue(red: Double, green: Double, blue: Double) -> Int {
        let parts = [red, green, blue].map { $0 <= 0.04045 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }
        let l = cbrt(0.4122214708 * parts[0] + 0.5363325363 * parts[1] + 0.0514459929 * parts[2])
        let m = cbrt(0.2119034982 * parts[0] + 0.6806995451 * parts[1] + 0.1073969566 * parts[2])
        let s = cbrt(0.0883024619 * parts[0] + 0.2817188376 * parts[1] + 0.6299787005 * parts[2])
        let a = 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s
        let b = 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s
        return (Int((atan2(b, a) * 180 / .pi).rounded()) + 360) % 360
    }
}
