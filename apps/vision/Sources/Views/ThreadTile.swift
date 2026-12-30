import OSLog
import SwiftUI

/// What stands for a thread among others, the same everywhere: its own picture, or else its
/// drawing, which the thread's header has as well.
struct ThreadTile: View {
    @Environment(AppModel.self) private var model
    @Environment(\.displayScale) private var displayScale
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @ScaledMetric(relativeTo: .subheadline) private var scale = 1.0
    let id: String
    let name: String
    /// How large it is at the usual text size.
    var side = 44.0
    /// What goes on in it, small at its corner.
    var sign: TileSign?
    @State private var made: Made?

    enum Look: Hashable, Sendable {
        /// By its hash.
        case picture(String)
        case drawing(TextureArt)
    }

    struct Need: Hashable, Sendable {
        let look: Look
        let side, scale: Double

        var name: String {
            switch look {
            case .picture(let hash): "\(hash) \(Int(side * scale))"
            case .drawing(let art): art.name
            }
        }
    }

    private struct Made {
        let id: String
        let need: Need
        /// Nil if it can't be drawn.
        let image: UIImage?
    }

    var body: some View {
        let cover = model.board.cover(of: id, named: name)
        let colours = SkyColours(hue: cover.hue)
        let side = (side * min(scale, 1.6)).rounded()
        let need = need(cover, side)
        let shape = RoundedRectangle(cornerRadius: side * TileSign.corner, style: .continuous)
        // The one from before stays until there's the next one.
        let made = made?.id == id ? made : nil
        let image = model.board.covers.known(need) ?? made?.image
        ZStack {
            Rectangle().fill(colours.tile)
            if let image {
                Image(uiImage: image).resizable().scaledToFill().transition(.opacity)
            } else if let made, made.need == need {
                Text(Self.letters(of: name))
                    .font(.system(size: side * 0.4, weight: .semibold))
                    .foregroundStyle(colours.onTile)
            }
        }
        .frame(width: side, height: side)
        .clipShape(shape)
        .overlay { shape.strokeBorder(Shade.hairline, lineWidth: 0.5) }
        .animation(.easeOut(duration: 0.15), value: image == nil)
        .overlay(alignment: .bottomTrailing) {
            if let sign {
                CornerSign(image: Image(sign: sign.symbol), sign: sign, side: side, own: colours.ink)
            }
        }
        .accessibilityHidden(true)
        .task(id: need) { await make(need, cover, side) }
    }

    private func need(_ cover: Cover, _ side: Double) -> Need {
        if let hash = cover.own.first?.hash {
            return Need(look: .picture(hash), side: side, scale: displayScale)
        }
        return drawing(cover, side)
    }

    private func drawing(_ cover: Cover, _ side: Double) -> Need {
        #if os(visionOS)
            let isDark = true
        #else
            let isDark = scheme == .dark
        #endif
        let art = TextureArt.tile(
            of: id, model.board.texture(of: id).shown(contrast), hue: cover.hue, isDark: isDark, side: side,
            scale: displayScale)
        return Need(look: .drawing(art), side: side, scale: displayScale)
    }

    private func make(_ need: Need, _ cover: Cover, _ side: Double) async {
        var image = await model.board.covers.thumbnail(need)
        if image == nil, !Task.isCancelled, case .picture = need.look {
            // Its picture may be gone from the server, or out of reach.
            image = await model.board.covers.thumbnail(drawing(cover, side))
        }
        guard !Task.isCancelled else { return }
        if image == nil {
            Self.log.error("Letters for \(id, privacy: .public): its drawing of \(side) points failed")
        }
        made = Made(id: id, need: need, image: image)
    }

    private static let log = Logger(subsystem: "DoubbleVision", category: "thumbnails")

    /// "WS" for "Web shop", "A" for "Attic".
    static func letters(of name: String) -> String {
        name.split { !$0.isLetter && !$0.isNumber }.prefix(2)
            .compactMap(\.first).map { String($0).localizedUppercase }.joined()
    }
}

/// The tile of a thread with how it stands.
struct StandingTile: View {
    @Environment(AppModel.self) private var model
    let thread: ThreadSummary
    var side = 30.0
    /// Whether only what waits for the person has a sign.
    var isQuiet = false

    var body: some View {
        let standing = model.board.standing(of: thread)
        ThreadTile(
            id: thread.id, name: thread.title, side: side,
            sign: isQuiet ? standing.waitingSign : standing.sign)
    }
}

/// Something of several threads, or of one that isn't known: its sign in a circle.
struct EventDisc: View {
    @ScaledMetric(relativeTo: .subheadline) private var scale = 1.0
    let sign: TileSign
    var side = 30.0

    var body: some View {
        let side = side * min(scale, 1.6)
        Image(sign: sign.symbol)
            .font(.system(size: side * 0.47, weight: .medium))
            .signed(in: sign.shade ?? .softWords)
            .frame(width: side, height: side)
            .background(Shade.hollow, in: .circle)
            .accessibilityHidden(true)
    }
}

extension Font {
    /// San Francisco that's `size` high at the usual text size. The system makes it larger, as its
    /// accessibility audit doesn't take one for that whose size was worked out here.
    static func growing(
        _ size: Double, _ weight: UIFont.Weight, with style: UIFont.TextStyle, at typeSize: DynamicTypeSize
    ) -> Font {
        let traits = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(typeSize))
        return Font(
            UIFontMetrics(forTextStyle: style).scaledFont(
                for: .systemFont(ofSize: size, weight: weight), compatibleWith: traits))
    }
}
