import CoreText
import UIKit

/// The fonts of a diagram, all of one size: other sizes are the same letters drawn larger, so
/// that they're exactly as wide as the plugin was told.
struct DiagramFonts: Hashable, Sendable {
    /// Whether the person has all text bold.
    let isBold: Bool

    @MainActor static var current: Self { .init(isBold: UIAccessibility.isBoldTextEnabled) }

    static let size = 12.0

    func font(_ weight: Int, isCode: Bool) -> UIFont {
        guard isCode else {
            return .systemFont(ofSize: Self.size, weight: weight >= 700 ? .bold : weight >= 600 ? .semibold : .regular)
        }
        let face = isBold ? CodeFont.strong : .plain
        return UIFont(name: face.rawValue, size: Self.size) ?? .monospacedSystemFont(ofSize: Self.size, weight: .regular)
    }
}

/// How wide each sign is that occurs, at a font size of 1.
struct DiagramWidths: Encodable, Equatable, Sendable {
    let text, bold, code: [String: Double]

    /// What the plugin takes.
    private static let (most, longest) = (4000, 40)
    /// What it adds itself: the letter at a request, and where it cuts a name off.
    private static let added = "R…"

    init(of dot: String, in fonts: DiagramFonts) {
        let signs = Set(dot + Self.added).filter { sign in
            String(sign).utf16.count <= Self.longest && !sign.unicodeScalars.allSatisfy { $0.value < 0x20 }
        }
        .sorted().prefix(Self.most).map(String.init)
        func widths(_ font: UIFont) -> [String: Double] {
            Dictionary(
                uniqueKeysWithValues: signs.map { sign in
                    let line = CTLineCreateWithAttributedString(NSAttributedString(string: sign, attributes: [.font: font]))
                    let width = CTLineGetTypographicBounds(line, nil, nil, nil) / DiagramFonts.size
                    return (sign, min(10, max(0, (width * 10000).rounded() / 10000)))
                })
        }
        text = widths(fonts.font(400, isCode: false))
        bold = widths(fonts.font(600, isCode: false))
        code = widths(fonts.font(400, isCode: true))
    }
}

/// The app's own colours for what a diagram has, in light or dark.
struct DiagramInk: Hashable, Sendable {
    let isDark: Bool

    private typealias Parts = SIMD3<Double>

    private var ink: Parts { isDark ? Parts(repeating: 0.93) : Parts(repeating: 0.1) }
    /// As the app's cards are.
    private var paper: Parts { isDark ? Parts(0x1C, 0x1C, 0x1E) / 255 : Parts(repeating: 1) }

    /// Those of the plugin's own page.
    private static func hue(_ hue: Diagram.Role.Hue) -> Parts {
        let parts: Parts =
            switch hue {
            case .yellow: .init(0xE6, 0xB8, 0x00)
            case .green: .init(0x2F, 0xB3, 0x44)
            case .cyan: .init(0x12, 0xA5, 0xC0)
            case .blue: .init(0x5B, 0x63, 0xE6)
            case .pink: .init(0xD9, 0x46, 0xC4)
            case .gray: .init(0x80, 0x80, 0x80)
            }
        return parts / 255
    }

    private func parts(_ role: Diagram.Role) -> Parts {
        func mixed(_ colour: Parts, _ share: Double) -> Parts { colour * share + paper * (1 - share) }
        return switch role {
        case .ink: ink
        case .paper: paper
        case .area: mixed(ink, 0.08)
        case .deepArea: mixed(ink, 0.16)
        case .tint(let hue): mixed(Self.hue(hue), isDark ? 0.26 : 0.2)
        case .name(let hue): mixed(Self.hue(hue), 0.65)
        }
    }

    func colour(_ role: Diagram.Role) -> CGColor {
        let parts = parts(role)
        return CGColor(srgbRed: parts.x, green: parts.y, blue: parts.z, alpha: 1)
    }
}

/// What a diagram is painted with.
struct DiagramLook: Hashable, Sendable {
    let ink: DiagramInk
    let fonts: DiagramFonts
}

extension Diagram {
    /// How far the paper goes around a name on a line.
    private static let halo = 3.0

    /// Paints what of it is within the context's clip, on any thread. The context counts from the
    /// top, in the diagram's own units.
    func paint(in context: CGContext, _ look: DiagramLook) {
        let clip = context.boundingBoxOfClipPath
        context.setFillColor(look.ink.colour(.paper))
        context.fill(clip)
        for shape in shapes {
            switch shape.form {
            case .path(let path, let stroke):
                let reach = -(stroke?.width ?? 0)
                guard path.boundingBoxOfPath.insetBy(dx: reach, dy: reach).intersects(clip) else { continue }
                if let fill = shape.fill {
                    context.addPath(path)
                    context.setFillColor(look.ink.colour(fill))
                    context.fillPath()
                }
                if let stroke {
                    context.addPath(path)
                    context.setStrokeColor(look.ink.colour(stroke.role))
                    context.setLineWidth(stroke.width)
                    context.setLineDash(phase: 0, lengths: stroke.dash)
                    context.strokePath()
                }
            case .text(let text):
                guard text.reach.intersects(clip) else { continue }
                paint(text, look.ink.colour(shape.fill ?? .ink), in: context, look)
            }
        }
    }

    private func paint(_ text: Shape.Text, _ colour: CGColor, in context: CGContext, _ look: DiagramLook) {
        context.saveGState()
        defer { context.restoreGState() }
        context.translateBy(x: text.place.x, y: text.place.y)
        context.rotate(by: text.turn * .pi / 180)
        let scale = text.size / DiagramFonts.size
        context.scaleBy(x: scale, y: scale)
        // Letters count from below.
        context.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        context.setLineJoin(.round)
        func draw(_ more: [NSAttributedString.Key: Any]) {
            for (index, runs) in text.lines.enumerated() {
                let words = NSMutableAttributedString()
                for run in runs {
                    let font = look.fonts.font(text.weight, isCode: run.code)
                    words.append(NSAttributedString(string: run.text, attributes: more.merging([.font: font]) { $1 }))
                }
                let line = CTLineCreateWithAttributedString(words)
                let width = CTLineGetTypographicBounds(line, nil, nil, nil)
                context.textPosition = CGPoint(x: -width * text.anchor, y: Double(index) * text.lead / scale)
                CTLineDraw(line, context)
            }
        }
        let (foreground, edge, thickness) = (
            NSAttributedString.Key(kCTForegroundColorAttributeName as String),
            NSAttributedString.Key(kCTStrokeColorAttributeName as String),
            NSAttributedString.Key(kCTStrokeWidthAttributeName as String)
        )
        if let halo = text.halo {
            draw([edge: look.ink.colour(halo), thickness: Self.halo / text.size * 100])
        }
        draw([foreground: colour])
    }

    /// All of it as a picture that fits into a size, with paper around it. Off the main thread.
    @concurrent
    func picture(in size: CGSize, scale: Double, _ look: DiagramLook) async -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        (format.scale, format.opaque) = (scale, true)
        return UIGraphicsImageRenderer(size: size, format: format).image { renderer in
            let context = renderer.cgContext
            let fit = min(size.width / box.width, size.height / box.height)
            context.translateBy(x: (size.width - box.width * fit) / 2, y: (size.height - box.height * fit) / 2)
            context.scaleBy(x: fit, y: fit)
            context.translateBy(x: -box.minX, y: -box.minY)
            paint(in: context, look)
        }
    }

    /// A part of it, where `scale` is how many pixels one of its units has.
    @concurrent
    func picture(of part: CGRect, scale: Double, _ look: DiagramLook) async -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        (format.scale, format.opaque) = (scale, true)
        return UIGraphicsImageRenderer(size: part.size, format: format).image { renderer in
            renderer.cgContext.translateBy(x: -part.minX, y: -part.minY)
            paint(in: renderer.cgContext, look)
        }
    }

    /// To copy or to share: its own size, sharp enough to go closer, but not without end.
    func copy(_ look: DiagramLook) async -> UIImage {
        let longest = max(box.width, box.height)
        return await picture(in: box.size, scale: min(3, max(1, 6000 / longest)), look)
    }
}

extension Diagram.Shape.Text {
    /// Where it may be at most, whichever way it's turned.
    fileprivate var reach: CGRect {
        let length = lines.map { $0.reduce(0) { $0 + $1.text.utf16.count } }.max() ?? 0
        let far = Double(length) * size * 1.2 + Double(lines.count) * lead + size
        return CGRect(x: place.x - far, y: place.y - far, width: 2 * far, height: 2 * far)
    }
}
