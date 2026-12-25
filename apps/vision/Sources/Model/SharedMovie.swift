import AVFoundation
import UniformTypeIdentifiers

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
            try await export.export(to: result, as: .mp4)
            if try result.byteCount <= limit { return result }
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

extension URL {
    var byteCount: Int {
        get throws { try resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0 }
    }
}
