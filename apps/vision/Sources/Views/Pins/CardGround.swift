import SwiftUI

/// A card's ground in the hue of its thread. White is legible on it.
struct CardGround: Equatable, Sendable {
    let shade: Shade
    private let hue: Int
    private let isDarker: Bool

    /// - Parameter hue: in OKLCH, in which colours of one lightness look as light as each other.
    init(hue: Int, isDarker: Bool = false) {
        self.hue = hue
        self.isDarker = isDarker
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
            let isNight = scheme == .dark
        #endif
        return .own(hue: hue, on: isDarker ? .dark : isNight ? .darkCard : .card)
    }
}
