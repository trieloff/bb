import SwiftUI

/// What a thread looks like in a list: its last picture, or else the letters of whom
/// it works for, in the colour of its header.
struct ThreadTile: View {
    @Environment(\.dynamicTypeSize) private var typeSize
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
                    .font(.growing(Self.usual * 0.4, .semibold, with: .headline, at: typeSize))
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
        // Near ones can't be told apart.
        Double(name.steadyHash % 12) / 12
    }
}

/// A thread among others where there's little room: a disc in its colour. How the thread
/// stands keeps its own sign and colour on it.
struct ThreadDisc<Sign: View>: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .subheadline) private var scale = 1.0
    /// Nil for something of several threads, or of one that isn't known.
    let colours: SkyColours?
    var side = 30.0
    /// How large what's on it is.
    var share = 0.47
    /// Whether it's as large as the text wants it, rather than only up to 1.6 times.
    var growsOn = false
    @ViewBuilder let sign: Sign

    var body: some View {
        let usual = side
        let side = usual * (growsOn ? scale : min(scale, 1.6))
        sign
            .font(
                growsOn
                    ? .growing(usual * share, .medium, with: .subheadline, at: typeSize)
                    : .system(size: side * share, weight: .medium))
            .foregroundStyle(colours?.onTile ?? .softWords)
            .frame(width: side, height: side)
            .background(colours?.tile ?? .hollow, in: .circle)
    }
}

extension ThreadDisc where Sign == Text {
    /// With the letters of whom it works for. They grow as far as the words beside them, and the
    /// disc with them: where there's no room for that, a list leaves it out.
    init(_ place: String, colours: SkyColours?) {
        self.init(colours: colours, share: 0.4, growsOn: true) {
            Text(ThreadTile.letters(of: place))
        }
    }
}

extension Font {
    /// San Francisco that's `size` high at the usual text size. The system makes it larger, as its
    /// accessibility audit doesn't take one for that whose size was worked out here.
    fileprivate static func growing(
        _ size: Double, _ weight: UIFont.Weight, with style: UIFont.TextStyle, at typeSize: DynamicTypeSize
    ) -> Font {
        let traits = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(typeSize))
        return Font(
            UIFontMetrics(forTextStyle: style).scaledFont(
                for: .systemFont(ofSize: size, weight: weight), compatibleWith: traits))
    }
}
