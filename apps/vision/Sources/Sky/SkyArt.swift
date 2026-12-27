import CoreImage
import CoreImage.CIFilterBuiltins
import ImageIO
import UIKit

/// Draws the picture of a band once, off the main thread: a little out of focus, more so
/// behind the clock, and darker towards the top, for what's over it to be legible.
enum SkyArt {
    /// Where a tall picture shows from: rather its upper part, where faces and skies are.
    private static let middle = 0.42
    private static let blur = (all: 1.3, clock: 7.0)
    /// In linear light the shadow would be much fainter.
    nonisolated(unsafe) private static let context = CIContext(options: [
        .cacheIntermediates: false,
        .workingColorSpace: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
    ])

    @concurrent
    static func band(_ data: Data, size: CGSize, scale: Double, isBare: Bool = false) async -> UIImage? {
        guard size.width >= 1, size.height >= 1,
            let source = CGImageSourceCreateWithData(data as CFData, nil),
            let picture = CGImageSourceCreateThumbnailAtIndex(
                source, 0,
                [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: 1800,
                ] as CFDictionary)
        else { return nil }
        // Blurring takes in what's beside a pixel, so there's more of the picture around it.
        let margin = (3 * blur.clock * scale).rounded()
        let place = CGRect(
            x: margin, y: margin, width: (size.width * scale).rounded(),
            height: (size.height * scale).rounded())
        guard let part = part(of: picture, in: place, margin: margin) else { return nil }
        let whole = CIImage(cgImage: part)
        if isBare {
            return context.createCGImage(whole.cropped(to: place), from: place)
                .map { UIImage(cgImage: $0, scale: scale, orientation: .up) }
        }
        func blurred(_ radius: Double) -> CIImage {
            let filter = CIFilter.gaussianBlur()
            filter.inputImage = whole
            filter.radius = Float(radius * scale)
            return (filter.outputImage ?? whole).cropped(to: place)
        }
        let blend = CIFilter.blendWithMask()
        blend.inputImage = blurred(blur.clock)
        blend.backgroundImage = blurred(blur.all)
        blend.maskImage = fade(
            in: place, from: (place.maxY - place.height * 0.3, .white),
            to: (place.maxY - place.height * 0.6, .black))
        // Core Image counts from the bottom.
        let shadow = fade(
            in: place,
            from: (place.maxY - place.height * 0.15, CIColor(red: 0, green: 0, blue: 0, alpha: 0.58)),
            to: (place.minY, CIColor(red: 0, green: 0, blue: 0, alpha: 0.05)))
        guard let art = blend.outputImage?.cropped(to: place), let shadow,
            let image = context.createCGImage(shadow.composited(over: art), from: place)
        else { return nil }
        return UIImage(cgImage: image, scale: scale, orientation: .up)
    }

    private static func fade(
        in place: CGRect, from start: (y: Double, colour: CIColor), to end: (y: Double, colour: CIColor)
    ) -> CIImage? {
        let fade = CIFilter.linearGradient()
        fade.point0 = CGPoint(x: 0, y: start.y)
        fade.point1 = CGPoint(x: 0, y: end.y)
        fade.color0 = start.colour
        fade.color1 = end.colour
        return fade.outputImage?.cropped(to: place)
    }

    /// The part that fills `place`, in the middle of a larger one that begins at zero.
    private static func part(of picture: CGImage, in place: CGRect, margin: Double) -> CGImage? {
        let whole = place.insetBy(dx: -margin, dy: -margin).size
        guard
            let canvas = CGContext(
                data: nil, width: Int(whole.width), height: Int(whole.height), bitsPerComponent: 8,
                bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        let (width, height) = (Double(picture.width), Double(picture.height))
        // Large enough that the margins at the sides have something in them, too.
        let factor = max(whole.width / width, whole.height / height)
        let shown = CGSize(width: width * factor, height: height * factor)
        canvas.interpolationQuality = .high
        canvas.draw(
            picture,
            in: CGRect(
                x: (whole.width - shown.width) / 2, y: (whole.height - shown.height) * (1 - middle),
                width: shown.width, height: shown.height))
        return canvas.makeImage()
    }
}
