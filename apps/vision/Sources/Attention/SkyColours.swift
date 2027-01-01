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
    /// What it wrote to another thread, in there: between what's behind the messages and what
    /// the person wrote.
    var letter: Shade { shade((0.936, 0.026), (0.262, 0.042), glass: glass(0.55, 0.08, 0.36)) }
    /// Words in the thread's colour.
    var ink: Shade { shade((0.43, 0.085), (0.83, 0.075)) }
    /// Three depths of it, from light to dark, and what a thread has until its texture is drawn.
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
    /// What stands for the thread among others: a tile or a disc, and letters on it.
    var tile: Shade { shade((0.905, 0.045), (0.34, 0.05), glass: glass(0.5, 0.085, 0.6)) }
    /// Behind a question among other words, which are as dark on it as elsewhere.
    var band: Shade { shade((0.90, 0.06), (0.38, 0.06), glass: glass(0.5, 0.085, 0.6)) }
    /// A line that stands for it, on a card or the ground.
    var strip: Shade { shade((0.58, 0.15), (0.72, 0.13)) }
    var onTile: Shade { shade((0.40, 0.085), (0.90, 0.05)) }

    // MARK: - The colour across from it

    /// For what one can act on: the colour across from the thread's. From red over amber to
    /// green, colours mean something here, and what's between them is brown. If it's one of
    /// those, it's turned on to the closer end of what's left, from cyan to rose.
    var across: Int {
        let opposite = (hue + 180) % 360
        guard !Self.free.contains(opposite) else { return opposite }
        let beyondRose = (opposite - Self.free.upperBound + 360) % 360
        let beforeCyan = (Self.free.lowerBound - opposite + 360) % 360
        return beyondRose <= beforeCyan ? Self.free.upperBound : Self.free.lowerBound
    }
    private static let free = 215...345

    /// The button for what's next.
    var main: Shade { shade((0.885, 0.058), (0.92, 0.045), hue: across) }
    var onMain: Shade { shade((0.27, 0.05), (0.22, 0.03), hue: across) }

    /// For everything the app has its own blue for elsewhere.
    /// - Parameter isStrong: whether the person wants more contrast.
    func accents(isStrong: Bool = false) -> Accents {
        let words = isStrong
            ? shade((0.35, 0.11), (0.92, 0.05), hue: across, glass: glass(0.95, 0.035, hue: across))
            : shade((0.44, 0.12), (0.81, 0.10), hue: across, glass: glass(0.90, 0.06, hue: across))
        return Accents(
            suggestion: isStrong
                ? shade((0.42, 0.12), (0.45, 0.12), hue: across)
                : shade((0.52, 0.13), (0.54, 0.12), hue: across),
            link: words,
            linkGround: Shade(
                glass(0.52, 0.13, 0.12, hue: across), dark: glass(0.70, 0.12, 0.26, hue: across),
                glass: glass(0.75, 0.10, 0.3, hue: across)),
            inWords: words)
    }

    private typealias Tone = (lightness: Double, chroma: Double)

    private func shade(_ light: Tone, _ dark: Tone, hue: Int? = nil, glass: Color? = nil) -> Shade {
        let hue = Double(hue ?? self.hue)
        return Shade(
            Color(lightness: light.lightness, chroma: light.chroma, hue: hue),
            dark: Color(lightness: dark.lightness, chroma: dark.chroma, hue: hue), glass: glass)
    }

    private func glass(
        _ lightness: Double, _ chroma: Double, _ opacity: Double = 1, hue: Int? = nil
    ) -> Color {
        Color(lightness: lightness, chroma: chroma, hue: Double(hue ?? self.hue)).opacity(opacity)
    }
}

extension EnvironmentValues {
    /// The colours of the thread it's in; nil outside of one.
    @Entry var sky: SkyColours?
}

extension View {
    /// Everything in it is in the colours of a thread. Without any it's in the app's own.
    func colours(of sky: SkyColours?) -> some View {
        tintedByThread().modifier(ThreadColours(sky: sky))
    }

    /// The same for what's above a bar, whose buttons are to stay as they are elsewhere. What's
    /// in there is `tintedByThread`.
    func coloursBesideBars(of sky: SkyColours?) -> some View { modifier(ThreadColours(sky: sky)) }

    /// Has the system's own controls and links go along.
    func tintedByThread() -> some View { modifier(ThreadTint()) }
}

private struct ThreadTint: ViewModifier {
    @Environment(\.accents) private var accents

    func body(content: Content) -> some View { content.tint(accents == nil ? nil : Shade.link) }
}

private struct ThreadColours: ViewModifier {
    @Environment(\.colorSchemeContrast) private var contrast
    let sky: SkyColours?

    func body(content: Content) -> some View {
        content
            .environment(\.sky, sky)
            .environment(\.accents, sky?.accents(isStrong: contrast == .increased))
    }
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

    /// The same in sRGB, from 0 to 255. What a screen can't show is as strong as it can be.
    static func screen(_ lightness: Double, _ chroma: Double, _ hue: Double) -> SIMD3<Float> {
        func isShown(_ parts: [Double]) -> Bool { parts.allSatisfy { (-0.0005...1.0005).contains($0) } }
        var parts = linear(lightness, chroma, hue)
        if !isShown(parts) {
            var (low, high) = (0.0, chroma)
            for _ in 0..<18 {
                let middle = (low + high) / 2
                if isShown(linear(lightness, middle, hue)) { low = middle } else { high = middle }
            }
            parts = linear(lightness, low, hue)
        }
        let shown = parts.map { part -> Float in
            let part = min(1, max(0, part))
            return Float(255 * (part <= 0.0031308 ? 12.92 * part : 1.055 * pow(part, 1 / 2.4) - 0.055))
        }
        return SIMD3(shown[0], shown[1], shown[2])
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
