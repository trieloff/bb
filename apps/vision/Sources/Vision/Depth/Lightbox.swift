import RealityKit
import SwiftUI

/// A picture at the back of a lit box, over the same picture flat. That one shows until the box
/// is there, and stays if one can see through it in places.
struct Lightbox: View {
    @Environment(\.boxCorners) private var corners
    let picture: UIImage
    /// Which part of it is left out where it's higher or wider than the opening.
    var alignment = Alignment.center
    @State private var made: Made?

    /// As a share of its height, and the most in points.
    private static let depth = (share: 0.35, most: 90.0)

    private struct Kind: Equatable {
        let picture: ObjectIdentifier
        let size: CGSize
    }

    private struct Made {
        let kind: Kind
        let picture: CGImage
        let walls: BoxWalls
    }

    var body: some View {
        GeometryReader { proxy in
            let kind = Kind(picture: ObjectIdentifier(picture), size: proxy.size)
            ZStack {
                if let made {
                    BoxView(size: made.kind.size, corners: corners) { await fill($0, with: made) }
                        .id(made.kind.picture)
                        .id(made.kind.size.width)
                        .id(made.kind.size.height)
                        .scaleEffect(
                            x: proxy.size.width / made.kind.size.width, y: proxy.size.height / made.kind.size.height)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .task(id: kind) {
                guard kind.size.width >= 1, kind.size.height >= 1, picture.imageOrientation == .up,
                    let whole = picture.cgImage
                else { return made = nil }
                // The window may still change.
                if made != nil { do { try await Task.sleep(for: .milliseconds(120)) } catch { return } }
                let shown = whole.filling(kind.size, from: alignment)
                let walls = await BoxWalls.lit(by: shown)
                if !Task.isCancelled { made = walls.map { Made(kind: kind, picture: shown, walls: $0) } }
            }
        }
        .allowsHitTesting(false)
    }

    private func fill(_ box: Box, with made: Made) async -> Bool {
        guard let sheet = await BoxSheet(made.picture) else { return false }
        let depth = min(Self.depth.most, box.size.height * Self.depth.share)
        await box.addWalls(made.walls, depth: depth)
        box.add(sheet, size: box.size, at: [0, 0, Float(-depth)])
        return true
    }
}

extension CGImage {
    /// The part of it that shows where it fills this size.
    fileprivate func filling(_ size: CGSize, from alignment: Alignment) -> CGImage {
        let factor = min(Double(width) / size.width, Double(height) / size.height)
        let part = CGSize(width: size.width * factor, height: size.height * factor)
        let top = alignment.vertical == .top ? 0 : (Double(height) - part.height) / 2
        return cropping(to: CGRect(origin: CGPoint(x: (Double(width) - part.width) / 2, y: top), size: part)) ?? self
    }
}

/// The four sides of a box, with the light that the picture at its back throws on them.
struct BoxWalls: Sendable {
    enum Side: CaseIterable {
        case left, right, top, bottom

        var isUpright: Bool { self == .left || self == .right }
        /// How much of the light it gets: a floor more than a ceiling.
        fileprivate var share: Float {
            switch self {
            case .left, .right: 0.8
            case .top: 0.62
            case .bottom: 1
            }
        }
    }

    private(set) var images: [Side: CGImage] = [:]
    private static let (long, deep) = (96, 48)

    /// Nil if the picture is clear in places: there one would look into the dark.
    @concurrent
    static func lit(by picture: CGImage, strength: Float = 1) async -> BoxWalls? { BoxWalls(picture, strength) }

    init?(_ picture: CGImage, _ strength: Float = 1) {
        guard let light = EdgeLight(picture) else { return nil }
        for side in Side.allCases { images[side] = Self.wall(side, light, strength) }
    }

    private static func wall(_ side: Side, _ light: EdgeLight, _ strength: Float) -> CGImage? {
        let line = (0..<long).map { light.colour(side, (Float($0) + 0.5) / Float(long)) }
        return Pixels(width: side.isUpright ? deep : long, height: side.isUpright ? long : deep, hasAlpha: false) {
            x, y in
            /// From the picture at the back to the opening.
            let far =
                switch side {
                case .left: 1 - Float(x) / Float(deep)
                case .right: Float(x) / Float(deep)
                case .top: 1 - Float(y) / Float(deep)
                case .bottom: Float(y) / Float(deep)
                }
            let along = side.isUpright ? y : x
            let toCorner = Float(min(along, long - 1 - along)) / Float(long)
            // Where two sides meet it's darker, and most so right at the picture.
            let joints = (1 - 0.45 * exp(-toCorner * 16)) * (1 - 0.5 * exp(-far * 22))
            let fall = (0.10 + 0.80 * exp(-far * 1.9)) * joints * side.share * strength
            return SIMD4((line[along] * 0.9 + 0.05 * 255) * fall, 1)
        }.image
    }
}

/// The colours along a picture's edges.
private struct EdgeLight {
    private static let count = 24
    /// How far in from the edge a colour still counts.
    private static let deep = 5
    private let pixels: [SIMD3<Float>]

    init?(_ picture: CGImage) {
        let count = Self.count
        var bytes = [UInt8](repeating: 0, count: count * count * 4)
        let isDrawn = bytes.withUnsafeMutableBytes { bytes in
            guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                let context = CGContext(
                    data: bytes.baseAddress, width: count, height: count, bitsPerComponent: 8, bytesPerRow: count * 4,
                    space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return false }
            context.interpolationQuality = .high
            context.draw(picture, in: CGRect(x: 0, y: 0, width: count, height: count))
            return true
        }
        guard isDrawn, stride(from: 3, to: bytes.count, by: 4).allSatisfy({ bytes[$0] > 250 }) else { return nil }
        pixels = stride(from: 0, to: bytes.count, by: 4).map {
            SIMD3(Float(bytes[$0]), Float(bytes[$0 + 1]), Float(bytes[$0 + 2]))
        }
    }

    /// The mean of what's near the edge, at a share of its length from the left or the top.
    func colour(_ side: BoxWalls.Side, _ share: Float) -> SIMD3<Float> {
        let last = Self.count - 1
        var (sum, weight) = (SIMD3<Float>.zero, Float(0))
        for along in 0...last {
            let far = (Float(along) + 0.5) / Float(Self.count) - share
            let near = exp(-far * far * 90)
            for deep in 0..<Self.deep {
                let (x, y) =
                    switch side {
                    case .left: (deep, along)
                    case .right: (last - deep, along)
                    case .top: (along, deep)
                    case .bottom: (along, last - deep)
                    }
                sum += pixels[y * Self.count + x] * near
                weight += near
            }
        }
        return sum / weight
    }
}

extension Box {
    func addWalls(_ walls: BoxWalls, depth: Double) async {
        let (width, height) = (size.width, size.height)
        for (side, image) in walls.images {
            guard let sheet = await BoxSheet(image) else { continue }
            let wall = add(
                sheet, size: side.isUpright ? CGSize(width: depth, height: height) : CGSize(width: width, height: depth),
                at: .zero)
            let (x, y, turn): (Double, Double, simd_quatf) =
                switch side {
                case .left: (-width / 2, 0, .init(angle: .pi / 2, axis: [0, 1, 0]))
                case .right: (width / 2, 0, .init(angle: -.pi / 2, axis: [0, 1, 0]))
                case .bottom: (0, -height / 2, .init(angle: -.pi / 2, axis: [1, 0, 0]))
                case .top: (0, height / 2, .init(angle: .pi / 2, axis: [1, 0, 0]))
                }
            (wall.position, wall.orientation) = ([Float(x), Float(y), Float(-depth / 2)], turn)
        }
    }
}
