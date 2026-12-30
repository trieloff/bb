import Foundation

/// What the colour in a thread's header is made of. `ThreadDrawing` says which ones a thread has.
enum Texture: Int, CaseIterable, Sendable {
    /// Fine grain where the colour changes.
    case grain
    /// Dots of two inks on paper.
    case print
    /// Ribbed glass.
    case ribs
    /// Sheets of paper, each on the one behind it.
    case paper
    /// Thin paint in layers.
    case wash
    /// Chalk, rubbed on.
    case chalk
    /// Stones with joints between them.
    case mosaic
    /// Paper folded into triangles.
    case facets
    /// Stitches of a few yarns.
    case knit

    // MARK: Each of these stands for a language.

    /// Shapes cut from coloured paper, as Matisse did.
    case cutouts
    /// Tiles with quarters of circles, which fit whichever way they lie (Truchet).
    case quarters
    /// Feathers in rows, each over the one below.
    case feathers
    /// Iron that rusts, in the colour across from the thread's.
    case rust
    /// Dark and light stones on a board.
    case stones
    /// A snake's skin.
    case scales
    /// Fans of rings, as on Japanese cloth (seigaiha).
    case scallops
    /// Rows of holes in cards, as looms read them.
    case punched
    /// Combed paint on water, as inside the covers of old books.
    case marbled
    /// Boxes in boxes.
    case boxes
    /// Blocks in a stack, as on Roman floors.
    case cubes
    /// Cracks in old varnish.
    case craquelure
    /// Upright stitches stepped into flames, from Florence.
    case flames
    /// Broad stripes both ways.
    case tartan
    /// Uneven squares of many tones, after Klee.
    case squares
    /// Four seeds around each crossing, from Javanese batik (kawung).
    case seeds
    /// Bars, crosses and discs on one tilt, after Malevich.
    case bars
    /// Stones in stepped cells between walls of gold.
    case garnets
    /// Strips around a square, light on two sides, as on quilts.
    case logCabin
    /// Broad waves of dark and light stones, as on Copacabana's pavement.
    case waves
    /// Eight-pointed stars and the crosses between them, as in the Alhambra.
    case stars
    /// Slices of glass canes, each a flower (millefiori).
    case flowers
    /// Small dabs side by side, also in other colours.
    case points
    /// Chips of stone in cement.
    case terrazzo
    /// Small woods glued to hemp leaves (yosegi).
    case marquetry
    /// Rings cut in quarters, after Delaunay.
    case discs
    /// Roundels framed by pearls, from Persian silk.
    case pearls
    /// Squares in rows that lose their order, as the first computers drew them.
    case rubble
    /// A flat grid that swells, after Vasarely.
    case bulge

    /// Those that stand for no language.
    static let first = Array(allCases.prefix(9))

    /// - Parameter createdAt: nil if that isn't known.
    init(threadID: String, createdAt: Date?) {
        // The rest by 12 is taken: letters have their colour from it.
        let place = Int(threadID.steadyHash / 12) % Self.first.count
        let isNew = createdAt.map { $0 >= Self.moreSince } ?? false
        self = Self.first[isNew ? place : place % Self.oldest]
    }

    /// A thread from before that keeps the one it had of the first three.
    static let moreSince = Date(timeIntervalSince1970: 1_798_675_200)
    private static let oldest = 3

    /// Whether the band has no line at its end, as it goes over into what's below.
    func isOpenBelow(_ hasPicture: Bool) -> Bool {
        switch self {
        case .grain: true
        case .print, .ribs: false
        default: hasPicture
        }
    }
}

/// The shape of the colour in a thread that has no picture. There are few, so that each can be
/// told from the others where it's small: threads of one project have neighbouring colours.
enum Outline: Int, CaseIterable, Sendable {
    case peak, peakLeft, peakRight, twoPeaks, valley, rising, falling, level
    /// These aren't hills from below.
    case sun, corner, slant, arch, island, above

    init(threadID: String) {
        // What the letters' colour and the texture leave of it.
        self = Self.allCases[Int(threadID.steadyHash / 36) % Self.allCases.count]
    }

    /// How high a hill is, from the left edge to the right one, from 0 to 1.
    var heights: [Float]? {
        switch self {
        case .peak: [0, 0, 0.12, 0.62, 1, 0.62, 0.12, 0, 0]
        case .peakLeft: [0.3, 0.92, 0.92, 0.3, 0.04, 0, 0, 0, 0]
        case .peakRight: Self.peakLeft.heights?.reversed()
        case .twoPeaks: [0.05, 0.55, 1, 0.55, 0, 0.55, 1, 0.55, 0.05]
        case .valley: [1, 0.96, 0.7, 0.2, 0, 0.2, 0.7, 0.96, 1]
        case .rising: (0..<9).map { Float($0) / 8 }
        case .falling: Self.rising.heights?.reversed()
        case .level: .init(repeating: 0.5, count: 9)
        case .sun, .corner, .slant, .arch, .island, .above: nil
        }
    }

    /// How deep in it a place is, unless it's a hill. Places are shares of the size.
    /// - Parameters:
    ///   - soft: how far it is from its edge to its middle, about.
    ///   - wide: how much wider than high it is.
    func slope(_ x: Float, _ y: Float, soft: Float, wide: Float) -> Float {
        func disc(_ middle: SIMD2<Float>, _ radius: Float, _ wide: Float = 1) -> Float {
            let (across, down) = ((x - middle.x) * wide, y - middle.y)
            return (radius - (across * across + down * down).squareRoot()) / soft + 0.45
        }
        return switch self {
        case .sun: max(disc([0.68, 0.36], 0.17, wide) * 1.1, (y - 0.80) / soft + 0.35)
        case .corner: disc([1.02, 1.02], 0.62) + 0.1
        case .slant: ((1 - x) * 0.95 + y * 0.32 - 0.66) / soft + 0.45
        case .arch:
            1.05 - abs(((x - 0.5) * (x - 0.5) + (y - 1.05) * (y - 1.05)).squareRoot() - 0.52) / soft * 1.5
        case .island: disc([0.45, 0.54], 0.24, wide) + 0.12
        case .above: (0.48 - y + 0.10 * sin(x * 6)) / soft + 0.28
        default: 0
        }
    }
}

extension String {
    /// The same on every device and with every launch, unlike `hashValue` (FNV-1a).
    var steadyHash: UInt32 {
        unicodeScalars.reduce(2_166_136_261) { ($0 ^ $1.value) &* 16_777_619 }
    }
}
