import SwiftUI

/// All a pinned coordinator's card shows.
struct PinFace: Hashable {
    enum Sign: Hashable {
        /// It wants that from the person, and how often.
        case asking(Attention.Entry.Kind, count: Int)
        /// It stands still, or failed.
        case alarming
        case news
    }

    let name: String
    let hue: Int
    /// For what it has behind the water; without it that's only its colour.
    var threadID: String?
    /// Its first own picture, by its hash.
    var picture: String?
    /// Nil if nothing was open, or a server doesn't say what was.
    var water: WaterPart?
    var sign: Sign?
    var isWorking = false

    /// What fades over when it changes. The water does so many times a day, and by little.
    fileprivate var look: PinFace {
        var look = self
        look.water = nil
        look.picture = nil
        return look
    }
}

extension PinFace.Sign {
    /// That of the first entry, in the order of the Inbox. Loose ends have none here, and what's
    /// only new comes last.
    init?(_ entries: [Attention.Entry], hasNews: Bool) {
        let first = entries.filter { $0.kind != .loose }.min(by: Attention.Entry.comesBefore)
        switch first?.kind {
        case .stuck, .failed: self = .alarming
        case .ready: self = .asking(.ready, count: 1)
        case let kind?: self = .asking(kind, count: entries.count { $0.rank == first?.rank })
        case nil:
            guard hasNews else { return nil }
            self = .news
        }
    }

    fileprivate var symbol: String {
        switch self {
        case .asking(.secret, _): "key.fill"
        case .asking(.approval, _): "hand.raised.fill"
        case .asking(.plan, _): "list.clipboard.fill"
        case .asking(.ready, _): "play.fill"
        case .asking: "questionmark"
        case .alarming, .news: "exclamationmark"
        }
    }

    /// The number stands for itself where there's no room for both.
    fileprivate var number: Int? {
        if case .asking(_, let count) = self, count > 1 { count } else { nil }
    }
}

/// A pinned coordinator: its name riding on its water of the last week, on a ground of its
/// own. All sizes follow from the card's height.
struct PinCard: View {
    let face: PinFace
    var isSelected = false

    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reducesTransparency
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let isPlain = contrast == .increased
        let threadID = isPlain || reducesTransparency ? nil : face.threadID
        let ground = CardGround(
            hue: face.hue, isDarker: isPlain || reducesTransparency, hasArt: threadID != nil)
        GeometryReader { place in
            let size = place.size
            let name = RidingName.on(face.water, name: face.name, in: size, isLevel: isPlain)
            ZStack(alignment: .bottom) {
                if let threadID {
                    CardArt(threadID: threadID, face: face, plain: ground.shade, size: size)
                } else {
                    Rectangle().fill(ground.shade)
                    Rectangle().fill(
                        RadialGradient(
                            colors: [.white.opacity(0.07), .clear], center: UnitPoint(x: 0.2, y: 0.1),
                            startRadius: 0, endRadius: max(size.width, size.height)))
                }
                if let water = face.water {
                    WaterPiece(part: water, tint: ground.water(in: scheme), tail: WorkDot.margin)
                        .frame(height: RidingName.most(size.height))
                        .scaleEffect(y: name.lowered, anchor: .bottom)
                }
                PinWriting(face: face, name: name).id(face.look).transition(.opacity)
            }
            .animation(.easeInOut(duration: 0.3), value: face.look)
        }
        .clipShape(CardOutline())
        .overlay {
            if isSelected {
                CardOutline(outset: 3.5).stroke(Shade.link, lineWidth: 3)
            }
        }
    }
}

/// The thread's picture in its texture, or its drawing, as behind the bar over the thread. It's
/// the dark one always, for white to be legible on it.
private struct CardArt: View {
    let threadID: String
    let face: PinFace
    let plain: Shade
    let size: CGSize

    var body: some View {
        Textured(
            texture: Texture(threadID: threadID), outline: Outline(threadID: threadID),
            // All of it has something lying on it.
            place: .sky(bar: size.height + 12), colours: SkyColours(hue: face.hue), size: size,
            tiles: face.picture.map { [.band($0, size)] } ?? []
        ) {
            Rectangle().fill(plain)
        }
        .environment(\.colorScheme, .dark)
    }
}

/// A card's corners grow with it.
struct CardOutline: InsettableShape {
    var outset = 0.0

    func path(in rect: CGRect) -> Path {
        Path(
            roundedRect: rect.insetBy(dx: -outset, dy: -outset),
            cornerRadius: max(0, rect.height * 0.21 + outset), style: .continuous)
    }

    func inset(by amount: CGFloat) -> CardOutline { CardOutline(outset: outset - amount) }
}

/// What's in front of the water: the name, the sign, and a dot while it works.
private struct PinWriting: View {
    let face: PinFace
    let name: RidingName

    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ZStack(alignment: .topLeading) {
            Canvas { context, _ in
                for emoji in name.emoji {
                    context.draw(
                        Text(emoji.text).font(.system(size: name.fontSize)), at: emoji.center)
                }
                PlacedSign(face, on: name.surface.size, in: context, scheme)?.draw(context)
            }
            NameShape(letters: name.letters).fill(.white)
            if face.isWorking {
                let x = name.surface.size.width - WorkDot.margin
                WorkDot()
                    .position(
                        x: x, y: min(name.surface.height(at: x), name.surface.size.height - WorkDot.margin))
            }
        }
    }
}

/// A sign in the upper right corner. The water never gets up there.
private struct PlacedSign {
    let box: CGRect
    private let ground: Color
    private let parts: [(GraphicsContext.ResolvedText, CGPoint)]

    init?(_ face: PinFace, on size: CGSize, in context: GraphicsContext, _ scheme: ColorScheme) {
        guard let sign = face.sign else { return nil }
        let side = size.height * 0.23
        let margin = size.height * 0.1
        let corner = CGPoint(x: size.width - margin, y: margin)
        let words: Shade
        var symbol: String? = sign.symbol
        switch sign {
        case .asking(let kind, let count):
            words = kind.tone.words
            ground = kind.tone.ground.color(in: scheme)
            if count >= 10 { symbol = nil }
        case .alarming:
            words = Tone.red.words
            ground = Self.alarm.color(in: scheme)
        case .news:
            let center = CGPoint(x: corner.x - size.height * 0.06, y: corner.y + side * 0.33)
            let radius = size.height * 0.05
            box = CGRect(
                x: center.x - radius, y: center.y - radius, width: 2 * radius, height: 2 * radius)
            ground = .white
            parts = []
            return
        }
        let ink = words.color(in: scheme)
        let font = Font.system(size: side * 0.62, weight: .heavy)
        let texts = [
            symbol.map { Text(Image(systemName: $0)) }, sign.number.map { Text($0, format: .number) },
        ].compactMap(\.self).map { context.resolve($0.font(font).foregroundStyle(ink)) }
        let widths = texts.map { $0.measure(in: CGSize(width: 200, height: 200)).width }
        let gap = texts.count > 1 ? side * 0.12 : 0
        let content = widths.reduce(gap, +)
        let width = max(side, content + side * (texts.count > 1 ? 0.5 : 0.4))
        let box = CGRect(x: corner.x - width, y: corner.y, width: width, height: side)
        var x = box.midX - content / 2
        self.box = box
        parts = zip(texts, widths).map { text, width in
            defer { x += width + gap }
            return (text, CGPoint(x: x, y: box.midY))
        }
    }

    private static let alarm = Shade(Color(hex: 0xC4201A), dark: Color(hex: 0xDB3B31))

    func draw(_ context: GraphicsContext) {
        context.fill(Path(roundedRect: box, cornerRadius: box.height / 2), with: .color(ground))
        for (part, place) in parts { context.draw(part, at: place, anchor: .leading) }
    }
}

/// The letters as a shape of their own, which stays sharp however near one is.
private struct NameShape: Shape {
    let letters: Path

    func path(in rect: CGRect) -> Path { letters }
}
