import SwiftUI

/// What a thread looks like in a list: its last picture, or else the letters of whom
/// it works for, in a colour of their own.
struct ThreadTile: View {
    @ScaledMetric(relativeTo: .headline) private var side = Self.usual
    let image: UIImage?
    /// Whom it works for.
    let place: String

    private static let usual = 44.0

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: side * 0.23, style: .continuous)
        Group {
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Initials(text: Self.letters(of: place), hue: Self.hue(of: place), side: side)
            }
        }
        .frame(width: side, height: side)
        .clipShape(shape)
        .overlay { shape.strokeBorder(Shade.hairline, lineWidth: 0.5) }
        .accessibilityHidden(true)
    }

    private struct Initials: View {
        let text: String
        let hue: Double
        let side: Double

        var body: some View {
            Text(text)
                .font(.system(size: side * 0.4, weight: .semibold, design: .rounded))
                .foregroundStyle(ink)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(ground)
        }

        private var ink: Shade {
            Shade(
                Color(hue: hue, saturation: 0.55, brightness: 0.45),
                dark: Color(hue: hue, saturation: 0.25, brightness: 0.92))
        }

        private var ground: Shade {
            Shade(
                Color(hue: hue, saturation: 0.14, brightness: 0.93),
                dark: Color(hue: hue, saturation: 0.38, brightness: 0.32),
                glass: Color(hue: hue, saturation: 0.45, brightness: 0.5).opacity(0.6))
        }
    }

    /// "WS" for "Web shop", "A" for "Attic".
    static func letters(of name: String) -> String {
        name.split { !$0.isLetter && !$0.isNumber }.prefix(2)
            .compactMap(\.first).map { String($0).localizedUppercase }.joined()
    }

    /// The same for a name each time, on every device.
    static func hue(of name: String) -> Double {
        let sum = name.unicodeScalars.reduce(UInt32(2_166_136_261)) { ($0 ^ $1.value) &* 16_777_619 }
        // Near ones can't be told apart.
        return Double(sum % 12) / 12
    }
}
