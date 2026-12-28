import SwiftUI

/// A card's ground in the hue of its thread. White is legible on it.
struct CardGround: Equatable, Sendable {
    let shade: Shade

    /// - Parameter hue: in OKLCH, in which colours of one lightness look as light as each other.
    init(hue: Int, isDarker: Bool = false) {
        func tone(_ lightness: Double, _ chroma: Double) -> Color {
            Color(lightness: lightness, chroma: chroma, hue: Double(hue))
        }
        shade =
            isDarker
            ? Shade(tone(0.4, 0.09), dark: tone(0.31, 0.065), glass: tone(0.4, 0.075).opacity(0.92))
            : Shade(tone(0.5, 0.1), dark: tone(0.4, 0.075), glass: tone(0.54, 0.085).opacity(0.64))
    }
}
