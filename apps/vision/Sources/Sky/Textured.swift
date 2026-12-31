import SwiftUI

/// Something in a thread's texture. Until that's drawn there's what's plain.
struct Textured<Plain: View>: View {
    @Environment(AppModel.self) private var model
    @Environment(\.displayScale) private var scale
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    let drawing: ThreadDrawing
    let place: TextureArt.Place
    let colours: SkyColours
    let size: CGSize
    var tiles: [SkyArt.Tile] = []
    @ViewBuilder let plain: Plain
    @State private var drawn: Drawn?
    @State private var sight = DrawingLine.Sight()

    private struct Need: Equatable {
        var art: TextureArt
        var tiles: [SkyArt.Tile]

        /// Whether it's the same but for its size.
        func isLike(_ other: Need) -> Bool {
            var art = art
            art.size = other.art.size
            return art == other.art && tiles.map(\.hash) == other.tiles.map(\.hash)
        }
    }
    private struct Drawn { let need: Need, image: UIImage }

    var body: some View {
        let need = Need(art: art, tiles: tiles)
        let image = image(need)
        ZStack(alignment: .topLeading) {
            plain
            if let image {
                Group {
                    if image.isWhole {
                        Image(uiImage: image.image)
                    } else {
                        // While the window changes, the one from before will do.
                        Image(uiImage: image.image).resizable()
                    }
                }
                .frame(width: size.width, height: size.height, alignment: .topLeading)
                .transition(.opacity)
            }
            #if os(visionOS)
                if !tiles.isEmpty {
                    if need.art.isWhole, let image, image.isWhole { Lightbox(picture: image.image) }
                } else if need.art.hasSheets {
                    Papercut(art: need.art)
                }
            #endif
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .clipped()
        .animation(.quick, value: image == nil)
        .accessibilityHidden(true)
        .tells(sight, while: image?.isWhole != true)
        .task(id: need) {
            // Before the window is laid out it's not known how much the bars take.
            guard size.width >= 1, size.height >= 1 else { return }
            if drawn?.need.isLike(need) == true, drawn?.need != need {
                do { try await Task.sleep(for: .milliseconds(80)) } catch { return }
            }
            guard let image = await model.board.covers.drawn(need.art, need.tiles, for: sight), !Task.isCancelled
            else { return }
            drawn = Drawn(need: need, image: image)
        }
    }

    private func image(_ need: Need) -> (image: UIImage, isWhole: Bool)? {
        if let drawn, drawn.need == need { return (drawn.image, true) }
        if let known = model.board.covers.known(need.art, need.tiles) { return (known, true) }
        if let drawn, drawn.need.isLike(need) { return (drawn.image, false) }
        return nil
    }

    private var art: TextureArt {
        #if os(visionOS)
            let (isDark, isOnGlass) = (true, true)
        #else
            let (isDark, isOnGlass) = (scheme == .dark, false)
        #endif
        var art = TextureArt(
            texture: nil, place: place, hue: colours.hue, isDark: isDark, isOnGlass: isOnGlass, size: size,
            scale: DrawingLine.scale(scale))
        art.take(drawing, isPlain: contrast == .increased)
        return art
    }
}

extension Texture {
    /// None for who wants more contrast.
    func shown(_ contrast: ColorSchemeContrast) -> Texture? { contrast == .increased ? nil : self }
}

/// What a thread without pictures has, as its thumbnail does.
struct Hill: View {
    @Environment(AppModel.self) private var model
    let threadID: String
    let colours: SkyColours

    var body: some View {
        GeometryReader { proxy in
            Textured(
                drawing: model.board.drawing(of: threadID), place: .open, colours: colours, size: proxy.size
            ) {
                PlainSky(colours: colours)
            }
        }
        .accessibilityHidden(true)
    }
}

struct PlainSky: View {
    @Environment(\.self) private var environment
    let colours: SkyColours

    var body: some View {
        LinearGradient(
            colors: [colours.skyAbove, colours.skyBelow].map { $0.resolve(in: environment) },
            startPoint: .top, endPoint: .bottom)
    }
}
