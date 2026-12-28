import CoreGraphics
import Foundation
import UIKit

/// How a picture looks from afar. The Decisions plugin keeps small copies of a thread's
/// pictures and doesn't say where they're from, so that's how one is known again.
struct PictureTrace: Sendable {
    private static let side = 32
    /// How much brighter or darker a spot may be in a copy, of 255.
    private static let slack = 30

    private let shape: Double
    private let spots: [UInt8]

    init?(_ image: UIImage) {
        guard let picture = image.cgImage, picture.height > 0 else { return nil }
        let side = Self.side
        var spots = [UInt8](repeating: 0, count: side * side)
        let isDrawn = spots.withUnsafeMutableBytes { bytes in
            guard let context = CGContext(
                data: bytes.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
            else { return false }
            let all = CGRect(x: 0, y: 0, width: side, height: side)
            context.setFillColor(gray: 1, alpha: 1)
            context.fill(all)
            context.interpolationQuality = .high
            context.draw(picture, in: all)
            return true
        }
        guard isDrawn else { return nil }
        self.spots = spots
        shape = Double(picture.width) / Double(picture.height)
    }

    @concurrent
    static func read(_ file: URL) async -> PictureTrace? {
        // One size for both, so that fine lines blur alike.
        guard let image = await PictureReader.image(in: file, fitting: 256) else { return nil }
        return PictureTrace(image)
    }

    func isLike(_ other: PictureTrace) -> Bool {
        abs(shape / other.shape - 1) < 0.03
            && zip(spots, other.spots).allSatisfy { abs(Int($0) - Int($1)) <= Self.slack }
    }
}

extension Conversation {
    /// How many pictures of a thread are looked for, and in how many parts of its timeline.
    private static let (mostPictures, mostPages) = (60, 12)

    /// Tells of each picture in the thread, the latest first, that isn't one of its cover's.
    /// - Parameter isWanted: whether it's to go on. Each is loaded, which may take its time.
    func findPictures(
        besides hashes: [String], from covers: ThreadCovers, isWanted: () -> Bool, tell: (String) -> Void
    ) async {
        var known: [PictureTrace] = []
        for hash in hashes {
            if let file = await covers.file(of: hash), let trace = await PictureTrace.read(file) { known.append(trace) }
        }
        for source in await everyPicture() {
            while !Task.isCancelled, !isWanted() { try? await Task.sleep(for: .milliseconds(300)) }
            guard !Task.isCancelled else { return }
            // Whose file is gone needs no place.
            guard case .there(let file, _) = await fate(of: source) else { continue }
            if !known.isEmpty, let trace = await PictureTrace.read(file),
                let index = known.firstIndex(where: trace.isLike)
            {
                // Another one may look the same, and was counted as well.
                known.remove(at: index)
            } else if !Task.isCancelled {
                tell(source)
            }
        }
    }

    private func everyPicture() async -> [String] {
        struct Page: Decodable {
            struct Info: Decodable {
                struct Cursor: Decodable {
                    let anchorSeq: Int
                    let anchorId: String
                }
                let olderCursor: Cursor?
            }
            let timelinePage: Info
        }
        guard let engine = try? TimelineEngine() else { return [] }
        var sources: [String] = []
        var older: Page.Info.Cursor?
        for _ in 0..<Self.mostPages {
            var query = [
                URLQueryItem(name: "includeNestedRows", value: "true"),
                URLQueryItem(name: "deferContent", value: "true"),
                URLQueryItem(name: "segmentLimit", value: "20"),
            ]
            if let older {
                query.append(URLQueryItem(name: "beforeAnchorSeq", value: String(older.anchorSeq)))
                query.append(URLQueryItem(name: "beforeAnchorId", value: older.anchorId))
            }
            let call = ThreadBoard.Request(method: "GET", path: "threads/\(threadID)/timeline", query: query)
            guard !Task.isCancelled, let data = try? await ThreadBoard.send(call, session),
                let found = try? await engine.pictures(String(decoding: data, as: UTF8.self), most: Self.mostPictures)
            else { break }
            for source in found where !sources.contains(source) { sources.append(source) }
            older = (try? JSONDecoder().decode(Page.self, from: data))?.timelinePage.olderCursor
            if older == nil || sources.count >= Self.mostPictures { break }
        }
        return Array(sources.prefix(Self.mostPictures))
    }
}
