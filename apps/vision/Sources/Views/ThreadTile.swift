import SwiftUI

/// What a thread looks like in a list: its last picture, or else the letters of whom
/// it works for, in the colour of its header.
struct ThreadTile: View {
    @ScaledMetric(relativeTo: .headline) private var side = Self.usual
    let image: UIImage?
    /// Whom it works for.
    let place: String
    let colours: SkyColours

    private static let usual = 44.0

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: side * 0.23, style: .continuous)
        Group {
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Text(Self.letters(of: place))
                    .font(.system(size: side * 0.4, weight: .semibold))
                    .foregroundStyle(colours.onTile)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(colours.tile)
            }
        }
        .frame(width: side, height: side)
        .clipShape(shape)
        .overlay { shape.strokeBorder(Shade.hairline, lineWidth: 0.5) }
        .accessibilityHidden(true)
    }

    /// "WS" for "Web shop", "A" for "Attic".
    static func letters(of name: String) -> String {
        name.split { !$0.isLetter && !$0.isNumber }.prefix(2)
            .compactMap(\.first).map { String($0).localizedUppercase }.joined()
    }

    /// The same for a name each time, on every device.
    nonisolated static func hue(of name: String) -> Double {
        let sum = name.unicodeScalars.reduce(UInt32(2_166_136_261)) { ($0 ^ $1.value) &* 16_777_619 }
        // Near ones can't be told apart.
        return Double(sum % 12) / 12
    }
}

/// A thread among others where there's little room: a disc in its colour. How the thread
/// stands keeps its own sign and colour on it.
struct ThreadDisc<Sign: View>: View {
    @ScaledMetric(relativeTo: .subheadline) private var scale = 1.0
    /// Nil for something of several threads, or of one that isn't known.
    let colours: SkyColours?
    var side = 30.0
    /// How large what's on it is.
    var share = 0.47
    @ViewBuilder let sign: Sign

    var body: some View {
        let side = side * min(scale, 1.6)
        sign
            .font(.system(size: side * share, weight: .medium))
            .foregroundStyle(colours?.onTile ?? .softWords)
            .frame(width: side, height: side)
            .background(colours?.tile ?? .hollow, in: .circle)
    }
}

extension ThreadDisc where Sign == Text {
    /// With the letters of whom it works for.
    init(_ place: String, colours: SkyColours?) {
        self.init(colours: colours, share: 0.4) { Text(ThreadTile.letters(of: place)) }
    }
}
