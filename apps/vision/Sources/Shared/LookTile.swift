import SwiftUI

/// What goes on in a thread, or what kind of thing it is.
struct TileSign: Equatable {
    let symbol: String
    /// Nil for the thread's own.
    var shade: Shade?

    /// How round a tile is, as a share of its side at every size.
    static let corner = 0.23
}

/// A sign in a circle over the corner of a tile, which leaves the picture free.
struct CornerSign: View {
    /// The app has more signs than its widgets, so whoever draws it makes the image.
    let image: Image
    let sign: TileSign
    /// The tile's.
    let side: Double
    /// The thread's colour.
    let own: Shade
    /// How far before the tile it stands in the room, on Apple Vision Pro.
    var front = 0.0

    /// Nothing shows through it, wherever it is.
    private static let ground = Shade(.white, dark: Color(hex: 0x1C1C1E), glass: Color(hex: 0x2C2D35))

    var body: some View {
        let size = max(14, side * 0.44)
        image
            .font(.system(size: size * 0.8, weight: .semibold))
            .signed(in: sign.shade ?? own)
            .frame(width: size, height: size)
            .background(Self.ground, in: .circle)
            #if os(visionOS)
                .offset(z: front)
            #endif
            .offset(x: size * 0.3, y: size * 0.3)
    }
}

/// A thread's tile where the app isn't: on widgets, the Lock Screen and the watch. It's drawn at
/// once, as they aren't drawn again for a picture that comes later.
struct LookTile: View {
    @Environment(\.displayScale) private var scale
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    let look: ThreadLook
    let side: Double
    var sign: TileSign?

    /// Drawings, as a watch draws the same page often.
    private static let drawn = NSCache<NSString, CGImage>()

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: side * TileSign.corner, style: .continuous)
        ZStack {
            Rectangle().fill(look.colours.tile)
            if let image { Image(decorative: image, scale: scale).resizable().scaledToFill() }
        }
        .frame(width: side, height: side)
        .clipShape(shape)
        .overlay(alignment: .bottomTrailing) {
            if let sign {
                // It stays while the device is locked.
                CornerSign(
                    image: Image(systemName: sign.symbol), sign: sign, side: side, own: look.colours.ink
                )
                .privacySensitive(false)
            }
        }
        .accessibilityHidden(true)
    }

    private var image: CGImage? {
        if let hash = look.picture, let picture = Thumbnails.image(hash) { return picture }
        #if os(visionOS)
            let isDark = true
        #else
            let isDark = scheme == .dark
        #endif
        let art = TextureArt.tile(
            look.drawing, isPlain: contrast == .increased, hue: look.hue, isDark: isDark, side: side,
            scale: scale)
        if let known = Self.drawn.object(forKey: art.name as NSString) { return known }
        let image = art.image()
        if let image { Self.drawn.setObject(image, forKey: art.name as NSString) }
        return image
    }
}
