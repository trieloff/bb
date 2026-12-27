import SwiftUI

/// A card's two depths of one hue, parted by its line: the larger the dark part, the longer
/// things take. White is legible on both.
struct CardGround: Equatable, Sendable {
    let above: Shade
    let below: Shade

    /// - Parameter hue: in OKLCH, in which colours of one lightness look as light as each other.
    init(hue: Int, isDarker: Bool = false) {
        func tone(_ lightness: Double, _ chroma: Double) -> Color {
            Color(lightness: lightness, chroma: chroma, hue: Double(hue))
        }
        above =
            isDarker
            ? Shade(tone(0.4, 0.09), dark: tone(0.31, 0.065), glass: tone(0.4, 0.075).opacity(0.92))
            : Shade(tone(0.5, 0.1), dark: tone(0.4, 0.075), glass: tone(0.54, 0.085).opacity(0.64))
        below =
            isDarker
            ? Shade(tone(0.28, 0.065), dark: tone(0.2, 0.045), glass: tone(0.27, 0.06).opacity(0.96))
            : Shade(tone(0.37, 0.08), dark: tone(0.29, 0.058), glass: tone(0.4, 0.07).opacity(0.8))
    }
}
