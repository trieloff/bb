import AVFoundation
import UIKit

/// A recording small enough for bb, which takes 35 MB for each file. A screen's
/// gets there in less than a minute.
enum SharedMovie {
    static let limit = 35 * 1024 * 1024

    /// The recording in full and as sharp as it can be in that space, in a file of
    /// its own; nil if it's too long for any.
    @concurrent
    static func fitting(_ url: URL, limit: Int = limit) async throws -> URL? {
        let asset = AVURLAsset(url: url)
        let duration = try await asset.load(.duration).seconds
        guard duration > 0 else { return nil }
        let rate = Double(limit) * 8 / duration
        for (preset, least) in sizes where rate >= least {
            guard let export = AVAssetExportSession(asset: asset, presetName: preset) else { continue }
            // It only tries to keep to this, so there's some room left.
            export.fileLengthLimit = Int64(limit) * 9 / 10
            let result = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).mp4")
            do {
                try await export.export(to: result, as: .mp4)
                if try result.byteCount <= limit { return result }
            } catch {
                try? FileManager.default.removeItem(at: result)
                throw error
            }
            try? FileManager.default.removeItem(at: result)
        }
        return nil
    }

    /// From sharp to coarse, each with what it takes a second at the least, in
    /// bits. Below that, trying would only take time.
    private static let sizes: [(preset: String, least: Double)] = [
        (AVAssetExportPresetHEVC1920x1080, 3_000_000),
        (AVAssetExportPreset1280x720, 950_000),
        (AVAssetExportPreset960x540, 500_000),
        (AVAssetExportPreset640x480, 0),
    ]
}

enum MovieReader {
    /// How wide it is for its height, the way it's held, and how long it goes on in whole
    /// seconds; nil if it can't be played, as before all of it is written.
    @concurrent
    static func facts(of file: URL) async -> (shape: Double, length: Duration)? {
        let asset = AVURLAsset(url: file)
        guard let length = try? await asset.load(.duration).seconds, length.isFinite, length > 0,
            let track = try? await asset.loadTracks(withMediaType: .video).first,
            let (size, turn) = try? await track.load(.naturalSize, .preferredTransform)
        else { return nil }
        let shown = CGRect(origin: .zero, size: size).applying(turn)
        guard shown.width > 0, shown.height > 0 else { return nil }
        return (shown.width / shown.height, .seconds(max(1, Int(length.rounded()))))
    }

    /// What it shows at a time, no larger than it's asked for.
    @concurrent
    static func still(of file: URL, fitting side: Double, at seconds: Double = 0) async -> UIImage? {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: file))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: side, height: side)
        return (try? await generator.image(at: CMTime(seconds: seconds, preferredTimescale: 600)).image).map { UIImage(cgImage: $0) }
    }
}

extension URL {
    var byteCount: Int {
        get throws { try resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0 }
    }
}
