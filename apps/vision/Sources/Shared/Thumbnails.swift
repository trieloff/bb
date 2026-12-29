import Foundation
import ImageIO
import Synchronization
import UniformTypeIdentifiers

/// Small copies of threads' pictures, in the folder that an app shares with its widgets.
enum Thumbnails {
    /// In pixels, enough for the largest place on the sharpest screen.
    private static let side = 132
    /// The widgets show one after the other, and nobody goes through more ahead.
    private static let most = 8

    private static let folder: URL = {
        let group = AppGroup.id.flatMap {
            FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: $0)
        }
        return (group?.appending(path: "Library/Caches") ?? .cachesDirectory).appending(path: "thumbnails")
    }()

    private static func file(_ hash: String) -> URL? {
        // It becomes the name of a file.
        guard !hash.isEmpty, hash.allSatisfy(\.isHexDigit) else { return nil }
        return folder.appending(path: "\(hash).jpg")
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

    /// Loads a picture by its hash.
    typealias Load = @Sendable (String) async throws -> Data

    /// How long anyone waits for pictures, however many there are. What waits for the person is
    /// worth more than how it looks.
    static let patience: Duration = .seconds(3)
    private static let underWay = Mutex<Set<String>>([])

    /// Brings those of what waits, the first cards' first, and lets go of the others.
    /// - Parameter looks: those of other threads to show.
    static func follow(
        _ attention: Attention, with looks: [ThreadLook] = [], within limit: Duration = patience, by load: @escaping Load
    ) async {
        var wanted: [String] = []
        let cards = attention.stops.prefix(most).compactMap { $0.entries.first?.shown.picture }
        for hash in cards + looks.compactMap(\.picture) where !wanted.contains(hash) { wanted.append(hash) }
        await bring(wanted, within: limit, by: load)
        let kept = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        for file in kept where !wanted.contains(file.deletingPathExtension().lastPathComponent) {
            try? FileManager.default.removeItem(at: file)
        }
    }

    /// Loads those that aren't here side by side. Whoever asks goes on when the time is over, and
    /// what comes later is there the next time.
    static func bring(_ hashes: [String], within limit: Duration = patience, by load: @escaping Load) async {
        let missing = hashes.filter { !has($0) && file($0) != nil }
            .filter { hash in underWay.withLock { $0.insert(hash).inserted } }
        guard !missing.isEmpty else { return }
        let (end, over) = AsyncStream.makeStream(of: Void.self)
        Task {
            await withTaskGroup(of: Void.self) { group in
                for hash in missing {
                    group.addTask {
                        if let picture = try? await load(hash) { keep(picture, as: hash) }
                        underWay.withLock { _ = $0.remove(hash) }
                    }
                }
            }
            over.finish()
        }
        let clock = Task {
            try? await Task.sleep(for: limit)
            over.finish()
        }
        for await _ in end {}
        clock.cancel()
    }
}

extension ServerLink {
    /// A thread's picture by its hash, at most 900 pixels wide.
    func picture(_ hash: String) async throws -> Data {
        try await send(
            "GET", "plugins/decisions/http/cover-picture", query: [URLQueryItem(name: "hash", value: hash)],
            canRepeat: true)
    }
}
