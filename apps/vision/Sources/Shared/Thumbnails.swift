import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Small copies of threads' pictures, in the folder that an app shares with its widgets.
enum Thumbnails {
    /// In pixels, enough for the largest place on the sharpest screen.
    private static let side = 132
    /// The widgets show one after the other, and nobody goes through more ahead.
    private static let most = 8

    private static let folder: URL? = AppGroup.id
        .flatMap { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: $0) }?
        .appending(path: "Library/Caches/thumbnails")

    private static func file(_ hash: String) -> URL? {
        // It becomes the name of a file.
        guard !hash.isEmpty, hash.allSatisfy(\.isHexDigit) else { return nil }
        return folder?.appending(path: "\(hash).jpg")
    }

    /// Nil if it isn't here.
    static func image(_ hash: String) -> CGImage? {
        file(hash).flatMap { CGImageSourceCreateWithURL($0 as CFURL, nil) }
            .flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) }
    }

    static func has(_ hash: String) -> Bool {
        file(hash).map { FileManager.default.fileExists(atPath: $0.path(percentEncoded: false)) } ?? false
    }

    static func keep(_ picture: Data, as hash: String) {
        guard let file = file(hash), let image = square(picture) else { return }
        try? FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = NSMutableData()
        guard
            let target = CGImageDestinationCreateWithData(
                data, UTType.jpeg.identifier as CFString, 1, nil)
        else { return }
        CGImageDestinationAddImage(target, image, nil)
        guard CGImageDestinationFinalize(target) else { return }
        // Widgets are read anew while the device is locked, too.
        try? (data as Data).write(
            to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    /// The middle of a picture, small.
    static func square(_ picture: Data) -> CGImage? {
        let options = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            // The short side has to be long enough.
            kCGImageSourceThumbnailMaxPixelSize: side * 3,
        ] as CFDictionary
        guard let source = CGImageSourceCreateWithData(picture as CFData, nil),
            let whole = CGImageSourceCreateThumbnailAtIndex(source, 0, options)
        else { return nil }
        let short = min(whole.width, whole.height)
        let middle = CGRect(
            x: (whole.width - short) / 2, y: (whole.height - short) / 2, width: short, height: short)
        guard let cut = whole.cropping(to: middle), short > side else { return whole.cropping(to: middle) }
        let context = CGContext(
            data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        context?.interpolationQuality = .high
        context?.draw(cut, in: CGRect(x: 0, y: 0, width: side, height: side))
        return context?.makeImage() ?? cut
    }

    /// Brings those of what waits, and lets go of the others.
    /// - Parameter looks: those of other threads to show.
    static func follow(
        _ attention: Attention, with looks: [ThreadLook] = [], by link: ServerLink
    ) async {
        guard let folder else { return }
        let wanted = Set(
            attention.stops.prefix(most).compactMap { $0.entries.first?.shown.picture }
                + looks.compactMap(\.picture))
        for hash in wanted where !has(hash) {
            guard
                let picture = try? await link.send(
                    "GET", "plugins/decisions/http/cover-picture",
                    query: [URLQueryItem(name: "hash", value: hash)], canRepeat: true)
            else { continue }
            keep(picture, as: hash)
        }
        let kept = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        for file in kept where !wanted.contains(file.deletingPathExtension().lastPathComponent) {
            try? FileManager.default.removeItem(at: file)
        }
    }
}
