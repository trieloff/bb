import CoreGraphics
import Foundation
import ImageIO

/// The icon's sign for the button that begins a talk: the orb before it opens, so that it takes
/// over from this picture unseen. It has the same colours on every ground.
extension Tool {
    /// In points, as `OrbFlight.sign`.
    private static let signSide = 26
    /// How much finer it's drawn, for smooth edges.
    private static let finer = 8

    static func sign(_ renderer: OrbRenderer, into folder: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var look = OrbLook()
        (look.way, look.opens, look.small) = (0, 1, 1)
        for scale in 1...3 {
            let side = signSide * scale
            guard let large = renderer.picture(look, side: side * finer, zoom: 1.2),
                let space = CGColorSpace(name: CGColorSpace.sRGB),
                let context = CGContext(
                    data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4, space: space,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { throw CocoaError(.featureUnsupported) }
            context.interpolationQuality = .high
            context.draw(large, in: CGRect(x: 0, y: 0, width: side, height: side))
            let file = folder.appending(path: "talk-\(scale)x.png")
            guard let picture = context.makeImage(),
                let out = CGImageDestinationCreateWithURL(file as CFURL, "public.png" as CFString, 1, nil)
            else { throw CocoaError(.fileWriteUnknown) }
            CGImageDestinationAddImage(out, picture, nil)
            guard CGImageDestinationFinalize(out) else { throw CocoaError(.fileWriteUnknown) }
        }
    }
}
