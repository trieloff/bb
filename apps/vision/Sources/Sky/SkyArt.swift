import ImageIO
import UIKit

/// Has a thread's texture drawn, off the main thread, with its pictures in it.
enum SkyArt {
    /// A picture and what it fills.
    struct Tile: Hashable, Sendable {
        let hash: String
        let frame: CGRect
        /// Where a tall one shows from.
        var middle = 0.5

        /// Alone behind the bar it's rather its upper part, where faces and skies are.
        static func band(_ hash: String, _ size: CGSize) -> Self {
            Tile(hash: hash, frame: CGRect(origin: .zero, size: size), middle: 0.42)
        }
    }

    @concurrent
    static func image(_ art: TextureArt, of tiles: [(Tile, Data)] = []) async -> UIImage? {
        var picture: Pixels?
        if !tiles.isEmpty {
            picture = pixels(tiles, width: art.width, height: art.height, scale: art.scale)
            guard picture != nil else { return nil }
        }
        return art.image(picture).map { UIImage(cgImage: $0, scale: art.scale, orientation: .up) }
    }

    private static func pixels(_ tiles: [(Tile, Data)], width: Int, height: Int, scale: Double) -> Pixels? {
        let pictures = tiles.compactMap { tile, data in
            CGImageSourceCreateWithData(data as CFData, nil).flatMap {
                CGImageSourceCreateThumbnailAtIndex(
                    $0, 0,
                    [
                        kCGImageSourceCreateThumbnailFromImageAlways: true,
                        kCGImageSourceCreateThumbnailWithTransform: true,
                        kCGImageSourceThumbnailMaxPixelSize: 1800,
                    ] as CFDictionary)
            }.map { (tile, $0) }
        }
        guard pictures.count == tiles.count else { return nil }
        return Pixels(width: width, height: height) { context in
            for (tile, picture) in pictures {
                // Core Graphics counts from the bottom.
                let place = CGRect(
                    x: tile.frame.minX * scale, y: Double(height) - tile.frame.maxY * scale,
                    width: tile.frame.width * scale, height: tile.frame.height * scale)
                let factor = max(
                    place.width / Double(picture.width), place.height / Double(picture.height))
                let (width, height) = (Double(picture.width) * factor, Double(picture.height) * factor)
                context.saveGState()
                context.clip(to: place)
                context.draw(
                    picture,
                    in: CGRect(
                        x: place.midX - width / 2,
                        y: place.minY - (height - place.height) * (1 - tile.middle),
                        width: width, height: height))
                context.restoreGState()
            }
        }
    }
}
