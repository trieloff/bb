import SwiftUI

/// A card's ground in the hue of its thread. White is legible on it.
struct CardGround: Equatable, Sendable {
    let shade: Shade
    private let hue: Int
    private let isDarker: Bool
    private let hasArt: Bool

    /// - Parameters:
    ///   - hue: in OKLCH, in which colours of one lightness look as light as each other.
    ///   - hasArt: whether there's a picture on it, which is always a dark one.
    init(hue: Int, isDarker: Bool = false, hasArt: Bool = false) {
        self.hue = hue
        self.isDarker = isDarker
        self.hasArt = hasArt
        func tone(_ lightness: Double, _ chroma: Double) -> Color {
            Color(lightness: lightness, chroma: chroma, hue: Double(hue))
        }
        shade =
            isDarker
            ? Shade(tone(0.4, 0.09), dark: tone(0.31, 0.065), glass: tone(0.4, 0.075).opacity(0.92))
            : Shade(tone(0.5, 0.1), dark: tone(0.4, 0.075), glass: tone(0.54, 0.085).opacity(0.64))
    }

    /// The water's colours on it.
    func water(in scheme: ColorScheme) -> WaterTint {
        #if os(visionOS)
            let isNight = false
        #else
            let isNight = scheme == .dark || hasArt
        #endif
        return .own(hue: hue, on: isDarker ? .dark : isNight ? .darkCard : .card)
    }
}
