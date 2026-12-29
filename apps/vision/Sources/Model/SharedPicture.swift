import Foundation
import ImageIO
import UniformTypeIdentifiers

/// A picture in a format anyone can open. An iPhone takes them as HEIC, which bb
/// turns away, since agents can't look at it.
struct SharedPicture: Sendable {
    let data: Data
    let type: UTType

    var ending: String { type.preferredFilenameExtension ?? "jpeg" }

    static func isNeeded(for type: UTType) -> Bool {
        type.preferredMIMEType?.hasPrefix("image/hei") == true
    }

    /// Its name, ending in what it is now rather than in what it was.
    static func name(_ suggested: String?, for type: UTType) -> String {
        var stem = suggested ?? (type.conforms(to: .image) ? "Image" : "File")
        let name = URL(filePath: stem)
        if let former = UTType(filenameExtension: name.pathExtension) {
            if former == type { return stem }
            if isNeeded(for: former) { stem = name.deletingPathExtension().lastPathComponent }
        }
        return "\(stem).\(type.preferredFilenameExtension ?? "bin")"
    }

    /// As large as it was, but upright, as not everyone turns it by what the
    /// camera noted. That stays behind, and with it where the picture was taken.
    /// - Parameter side: how long its sides may be at most.
    @concurrent
    static func converting(_ data: Data, side: Int? = nil) async -> SharedPicture? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let index = CGImageSourceGetPrimaryImageIndex(source)
        guard
            let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil)
                as? [CFString: Any],
            let width = properties[kCGImagePropertyPixelWidth] as? Int,
            let height = properties[kCGImagePropertyPixelHeight] as? Int,
            let image = CGImageSourceCreateThumbnailAtIndex(
                source, index,
                [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: min(max(width, height), side ?? .max),
                ] as CFDictionary)
        else { return nil }
        let isSeeThrough = properties[kCGImagePropertyHasAlpha] as? Bool == true
        let type: UTType = isSeeThrough ? .png : .jpeg
        let converted = NSMutableData()
        guard
            let destination = CGImageDestinationCreateWithData(
                converted, type.identifier as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImage(
            destination, image, [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return SharedPicture(data: converted as Data, type: type)
    }
}
