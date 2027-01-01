import OSLog
import SwiftUI

// The shape says what something is: a rounded rectangle is a thread, coordinators included, and
// a circle a project, a trigger or an event. Every place takes them from here, and what isn't in
// the app takes `LookTile`.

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
    @State private var sight = DrawingLine.Sight()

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

        /// The drawing to cut out of paper; nil for a picture, or for who wants more contrast.
        var paper: TextureArt? { if case .drawing(let art) = look, art.hasSheets { art } else { nil } }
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
        let known = model.board.covers.known(need)
        let image = known ?? made?.image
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
        .animation(.quick, value: image == nil)
        #if os(visionOS)
            .overlay { if let art = need.paper { Relief(art: art, side: side) } }
        #endif
        .overlay(alignment: .bottomTrailing) {
            if let sign {
                CornerSign(
                    image: Image(sign: sign.symbol), sign: sign, side: side, own: colours.ink,
                    front: need.paper == nil ? 0 : Sheets.height(side))
            }
        }
        .accessibilityHidden(true)
        .tells(sight, while: known == nil && made?.need != need)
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
            model.board.drawing(of: id), isPlain: contrast == .increased, hue: cover.hue, isDark: isDark,
            side: side, scale: DrawingLine.scale(displayScale))
        return Need(look: .drawing(art), side: side, scale: displayScale)
    }

    private func make(_ need: Need, _ cover: Cover, _ side: Double) async {
        var image = await model.board.covers.thumbnail(need, for: sight)
        if image == nil, !Task.isCancelled, case .picture = need.look {
            // Its picture may be gone from the server, or out of reach.
            image = await model.board.covers.thumbnail(drawing(cover, side), for: sight)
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

/// What stands for a project, the same everywhere: a circle with its picture, or else its
/// letters.
struct ProjectDisc: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .headline) private var scale = 1.0
    let id: String
    let name: String
    /// Behind its letters, or for an icon it shares. Without any it's the colour that the
    /// name gives.
    var colours: SkyColours?
    /// How large it is at the usual text size.
    var side = 44.0

    var body: some View {
        let colours = colours ?? SkyColours(hue: ThreadLook.hue(of: name))
        let image = model.board.projectPictures.look(of: id, hue: colours.hue)?.tile
        Group {
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Text(ThreadTile.letters(of: name))
                    .font(.growing(side * 0.36, .semibold, with: .headline, at: typeSize))
                    .foregroundStyle(colours.onTile)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(colours.tile)
            }
        }
        .frame(width: side * scale, height: side * scale)
        .clipShape(.circle)
        .overlay { Circle().strokeBorder(Shade.hairline, lineWidth: 0.5) }
        .animation(.quick, value: image == nil)
        .accessibilityHidden(true)
    }
}

/// Puts a project's picture in front of a row's words, with which its line begins.
struct BesideProjectDisc: ViewModifier {
    @Environment(\.dynamicTypeSize) private var typeSize
    let id: String
    let name: String
    var colours: SkyColours?

    func body(content: Content) -> some View {
        HStack(alignment: .top, spacing: 12) {
            // Large words need all the room.
            if !typeSize.isAccessibilitySize {
                ProjectDisc(id: id, name: name, colours: colours).padding(.top, 2)
            }
            content.alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
        }
    }
}

/// A trigger, such as an automation, or what goes on in several threads: its sign in a circle.
/// Together with a thread, it's at the corner of the thread's tile.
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

extension View {
    /// The line of a thread along a card with this corner, or for a row of a list. It's named as its
    /// `ThreadTile` is, so both have the same colour.
    func edge(ofThread id: String?, named name: String, inList: Bool = false, corner: Double = 0) -> some View {
        modifier(EdgeOfThread(id: id, name: name, isInList: inList, corner: corner))
    }
}

private struct EdgeOfThread: ViewModifier {
    @Environment(AppModel.self) private var model
    let id: String?
    let name: String
    let isInList: Bool
    let corner: Double

    func body(content: Content) -> some View {
        let colours = id.map { SkyColours(hue: model.board.cover(of: $0, named: name).hue) }
        if isInList { content.rowEdge(colours) } else { content.threadEdge(colours, corner: corner) }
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
