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
    let pace: Pace
    var sign: Sign?
    var isWorking = false

    init(name: String, hue: Int, pace: Pace, sign: Sign?, isWorking: Bool) {
        self.name = name
        self.hue = hue
        // How long it has stood still isn't on the card, and needn't draw it again.
        self.pace = Pace(id: pace.id, hours: pace.hours, state: pace.state)
        self.sign = sign
        self.isWorking = isWorking
    }
}

extension PinFace.Sign {
    /// What's asked comes before what stands still, and that before what's only new.
    init?(_ entries: [Attention.Entry], hasNews: Bool) {
        let asked = entries.filter { $0.kind.tone == .orange }
        if let first = asked.first {
            self = .asking(first.kind, count: asked.count)
        } else if entries.contains(where: { $0.kind.tone == .red }) {
            self = .alarming
        } else if let next = entries.first(where: { $0.kind == .ready }) {
            self = .asking(next.kind, count: 1)
        } else if hasNews {
            self = .news
        } else {
            return nil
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

/// A pinned coordinator: its name riding on the line of its last 14 days, on a ground of
/// its own that the line parts. All sizes follow from the card's height.
struct PinCard: View {
    let face: PinFace
    var isSelected = false

    var body: some View {
        ZStack {
            #if !os(visionOS)
                // Below both while one drawing fades into the next.
                Rectangle().fill(CardGround(hue: face.hue).above)
            #endif
            PinDrawing(face: face).id(face).transition(.opacity)
        }
        .animation(.easeInOut(duration: 0.3), value: face)
        .clipShape(CardOutline())
        .overlay {
            if isSelected {
                CardOutline(outset: 3.5).stroke(Shade.link, lineWidth: 3)
            }
        }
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

private struct PinDrawing: View {
    let face: PinFace

    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reducesTransparency

    private var isPlain: Bool { contrast == .increased }

    var body: some View {
        let ground = CardGround(hue: face.hue, isDarker: isPlain || reducesTransparency)
        ZStack {
            Canvas { context, size in
                let course = Course(face.pace, in: size, endsAtWork: true)
                let sign = PlacedSign(face, on: course, in: context, scheme)
                let name = RidingName.on(face.pace, name: face.name, in: size, isLevel: isPlain)
                drawGround(ground, along: course, in: context)
                drawLine(course, behind: name, and: sign, in: context)
                for emoji in name.emoji {
                    context.draw(
                        Text(emoji.text).font(.system(size: name.fontSize)), at: emoji.center)
                }
                sign?.draw(context)
                if face.showsWork(on: course) {
                    context.drawWork(on: course, in: tint, scheme: scheme)
                }
            }
            NameShape(face: face, isLevel: isPlain).fill(.white)
        }
    }

    private func drawGround(_ ground: CardGround, along course: Course, in context: GraphicsContext) {
        let all = Path(CGRect(origin: .zero, size: course.size))
        if course.isEmpty {
            context.fill(all, with: .color(ground.above.color(in: scheme)))
        } else {
            context.fill(course.above, with: .color(ground.above.color(in: scheme)))
            context.fill(course.below, with: .color(ground.below.color(in: scheme)))
        }
        let size = course.size
        context.fill(
            all,
            with: .radialGradient(
                Gradient(colors: [.white.opacity(0.07), .clear]),
                center: CGPoint(x: size.width * 0.2, y: size.height * 0.1), startRadius: 0,
                endRadius: max(size.width, size.height)))
    }

    private func drawLine(
        _ course: Course, behind name: RidingName, and sign: PlacedSign?, in context: GraphicsContext
    ) {
        let width = course.size.height * 0.025
        // It keeps off letters and signs, so that they stay easy to read.
        let gap = width * 0.8
        let near = sign.flatMap { $0.stretch(of: course, within: gap + width / 2) }
        // Behind a sign the line ends, unless its dot comes after it.
        let covered = near.map { $0.lowerBound...(face.showsWork(on: course) ? $0.upperBound : .infinity) }
        // Its place doesn't follow where the days end if the coordinator stands still.
        let mayCross = name.place == .across || course.standsStill
        guard mayCross || covered != nil else {
            return context.draw(course, in: tint, width: width, scheme: scheme)
        }
        context.drawLayer { layer in
            layer.draw(course, in: tint, width: width, scheme: scheme, covered: covered)
            layer.blendMode = .destinationOut
            if mayCross {
                layer.stroke(
                    name.letters, with: .color(.black),
                    style: StrokeStyle(lineWidth: gap * 2, lineJoin: .round))
                layer.fill(name.letters, with: .color(.black))
            }
            guard let sign, let covered else { return }
            layer.fill(sign.outline(gap), with: .color(.black))
            if covered.upperBound == .infinity {
                let size = course.size
                let start = min(sign.box.midX, covered.lowerBound + gap + width)
                layer.fill(
                    Path(CGRect(x: start, y: 0, width: size.width - start, height: size.height)),
                    with: .color(.black))
            }
        }
    }

    private var tint: Course.Tint { .onColor }
}

extension PinFace {
    /// Where the line ends high up, a sign is in the place of the dot.
    fileprivate func showsWork(on course: Course) -> Bool {
        guard isWorking, course.state == .working, let place = course.workPlace else { return false }
        return sign == nil || sign == .news || place.y > course.size.height * 0.33
    }
}

/// A sign in the upper right corner, worked out before the line that keeps off it.
private struct PlacedSign {
    let box: CGRect
    private let ground: Color
    private let parts: [(GraphicsContext.ResolvedText, CGPoint)]

    init?(_ face: PinFace, on course: Course, in context: GraphicsContext, _ scheme: ColorScheme) {
        guard let sign = face.sign else { return nil }
        let size = course.size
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
            // Left of the green dot, if that's up here.
            let isBesideWork =
                face.showsWork(on: course) && (course.workPlace?.y ?? 0) <= size.height * 0.33
            let center = CGPoint(
                x: corner.x - size.height * (isBesideWork ? 0.22 : 0.06), y: corner.y + side * 0.33)
            box = Path(around: center, size.height * 0.05).boundingRect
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

    func outline(_ gap: Double = 0) -> Path {
        let place = box.insetBy(dx: -gap, dy: -gap)
        return Path(roundedRect: place, cornerRadius: place.height / 2)
    }

    /// Along which a line is that close to it.
    func stretch(of course: Course, within distance: Double) -> ClosedRange<Double>? {
        let round = box.height / 2
        return course.stretch(near: box.insetBy(dx: round, dy: round), within: round + distance)
    }

    func draw(_ context: GraphicsContext) {
        context.fill(outline(), with: .color(ground))
        for (part, place) in parts { context.draw(part, at: place, anchor: .leading) }
    }
}

/// The letters as a shape of their own, which stays sharp however near one is.
private struct NameShape: Shape {
    let face: PinFace
    let isLevel: Bool

    func path(in rect: CGRect) -> Path {
        RidingName.on(face.pace, name: face.name, in: rect.size, isLevel: isLevel).letters
    }
}
