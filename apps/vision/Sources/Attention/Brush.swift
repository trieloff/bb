import Foundation

/// What the patterns are painted with. Places are in pixels, moved by what sets a thread's pieces
/// apart from another's.
struct Brush: Sendable {
    let hill: TextureArt.Hill
    /// A point, or a little more where a window is drawn anew at every angle.
    let point: Float
    /// Small there have to be a few pieces, and each still has to be told.
    let isSmall: Bool
    let isDark: Bool
    /// Whether it's one of several parts, which has pieces wherever it is.
    let isPart: Bool
    let size, shift: SIMD2<Float>
    let seed: Int
    /// Nothing lighter may lie there.
    let white: SIMD3<Float>
    /// The lightest pieces.
    let light: SIMD3<Float>
    let gold: SIMD3<Float>
    private let art: TextureArt
    private let ramp: [SIMD3<Float>]
    private let deepest: Float

    init(_ art: TextureArt) {
        self.art = art
        (hill, ramp, point, deepest) = (art.hill, art.ramp(), art.grown, art.deepest)
        (isSmall, isDark, isPart, seed) = (art.place == .tile, art.isDark, art.reach != nil, art.seed)
        size = SIMD2(Float(art.width), Float(art.height))
        shift = SIMD2(Float(seed % 251), Float(seed / 251 % 251)) * 1.37 * art.grown
        // White signs lie on a band.
        let isBelowSigns = art.isDark && art.place != .open && art.place != .tile
        let lightest = TextureArt.tone(ramp, 0.74)
        white = isBelowSigns ? lightest : SIMD3(repeating: 255)
        light =
            isBelowSigns
            ? lightest
            : art.isDark
                ? mix(TextureArt.tone(ramp, 0.9 * deepest), white, 0.28)
                : mix(TextureArt.tone(ramp, 0), white, 0.55)
        gold = isBelowSigns ? art.colour(0.45, 0.085) : art.isDark ? art.colour(0.77, 0.085) : art.colour(0.94, 0.035)
    }

    /// - Parameter size: in points, large and small.
    func side(_ size: Float, _ small: Float) -> Float { (isSmall ? small : size) * point }

    func tone(_ depth: Float) -> SIMD3<Float> { TextureArt.tone(ramp, clamp(depth) * deepest) }

    /// The tones of another colour that are as light.
    func tones(turnedBy turn: Double) -> @Sendable (Float) -> SIMD3<Float> {
        let (ramp, deepest) = (art.ramp(turn), deepest)
        return { TextureArt.tone(ramp, clamp($0) * deepest) }
    }

    func depth(_ x: Float, _ y: Float) -> Float { hill.depth(Int(x - shift.x), y - shift.y) }

    /// The same number from 0 to 1 for a piece each time.
    func chance(_ column: Int, _ row: Int, _ seed: UInt32) -> Float { TextureArt.Noise.at(column, row, seed) }

    static func floor(_ value: Float) -> Int { Int(value.rounded(.down)) }
    static func rest(_ value: Int, _ by: Int) -> Int { ((value % by) + by) % by }
}

extension TextureArt {
    /// How the pattern of a language is painted.
    func pattern() -> Paint {
        let brush = Brush(self)
        let paint: Paint =
            switch texture {
            case .cutouts: brush.cutouts()
            case .quarters: brush.quarters()
            case .feathers: brush.feathers()
            case .rust: brush.rust()
            case .stones: brush.stones()
            case .scales: brush.scales()
            case .scallops: brush.scallops()
            case .punched: brush.punched()
            case .marbled: brush.marbled()
            case .boxes: brush.boxes()
            case .cubes: brush.cubes()
            case .craquelure: brush.craquelure()
            case .flames: brush.flames()
            case .tartan: brush.tartan()
            case .squares: brush.squares()
            case .seeds: brush.seeds()
            case .bars: brush.bars()
            case .garnets: brush.garnets()
            case .logCabin: brush.logCabin()
            case .waves: brush.waves()
            case .stars: brush.stars()
            case .flowers: brush.flowers()
            case .points: brush.points()
            case .terrazzo: brush.terrazzo()
            case .marquetry: brush.marquetry()
            case .discs: brush.discs()
            case .pearls: brush.pearls()
            case .rubble: brush.rubble()
            case .bulge: brush.bulge()
            case .grain, .print, .ribs, .paper, .wash, .chalk, .mosaic, .facets, .knit, nil:
                { brush.tone(brush.depth($0, $1)) }
            }
        let shift = brush.shift
        return { paint($0 + shift.x, $1 + shift.y) }
    }
}
