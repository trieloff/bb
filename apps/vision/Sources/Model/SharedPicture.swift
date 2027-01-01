import Foundation
import ImageIO
import UniformTypeIdentifiers

/// A picture in a format anyone can open. An iPhone takes them as HEIC, which bb
/// turns away, since agents can't look at it, and a Mac copies them as TIFF.
struct SharedPicture: Sendable {
    let data: Data
    let type: UTType

    var ending: String { type.preferredFilenameExtension ?? "jpeg" }

    private static let known: [UTType] = [.png, .jpeg, .gif, .webP, .svg]

    static func isNeeded(for type: UTType) -> Bool {
        type.conforms(to: .image) && !known.contains { type.conforms(to: $0) }
    }

    /// Which of a picture's forms to take: rather one that says its format than any picture.
    static func best(of types: [UTType]) -> UTType? {
        types.first { $0.conforms(to: .image) && $0.preferredMIMEType != nil }
            ?? types.first { $0.conforms(to: .image) }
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

    /// What a Mac shares from a screenshot's window is an archive of its `NSImage`, with the
    /// picture in it.
    static func source(_ data: Data) -> CGImageSource? {
        func known(_ data: Data) -> CGImageSource? {
            CGImageSourceCreateWithData(data as CFData, nil).flatMap { CGImageSourceGetType($0) == nil ? nil : $0 }
        }
        if let source = known(data) { return source }
        let archive = try? PropertyListSerialization.propertyList(from: data, format: nil)
        let objects = (archive as? [String: Any])?["$objects"] as? [Any]
        return objects?.lazy.compactMap { $0 as? Data }.compactMap(known).first
    }

    private static let line = DispatchQueue(label: "net.trieloff.bbvision.pictures", qos: .userInitiated)

    /// One after another, and apart from the few threads that all tasks share: reading HEIC holds
    /// its thread until other threads have done their part. With all of them held, nothing in the
    /// app would go on.
    static func converting(_ data: Data, side: Int? = nil) async -> SharedPicture? {
        await withCheckedContinuation { converted in
            line.async { converted.resume(returning: convert(data, side: side)) }
        }
    }

    /// As large as it was, but upright, as not everyone turns it by what the
    /// camera noted. That stays behind, and with it where the picture was taken.
    /// - Parameter side: how long its sides may be at most.
    private static func convert(_ data: Data, side: Int?) -> SharedPicture? {
        guard let source = source(data) else { return nil }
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
