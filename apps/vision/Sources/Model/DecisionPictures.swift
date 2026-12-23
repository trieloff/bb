import Foundation
import ImageIO
import UniformTypeIdentifiers

/// The pictures of a question's options, as files the system can show.
extension ThreadBoard {
    /// Nil for one that can't be had, or isn't a picture the system knows.
    func picture(
        _ index: Int, of item: DecisionInbox.Card.Item, on card: DecisionInbox.Card
    ) async -> URL? {
        guard let session, let place = item.images.flatMap({ $0.indices.contains(index) ? $0[index] : nil })
        else { return nil }
        // A new card has the same ids for its items again.
        let posted = Int(card.subject.date.timeIntervalSince1970 * 1000)
        let folder = URL.temporaryDirectory.appending(
            path: "decisions/\(card.subject.id)-\(item.id)-\(posted)/\(index)")
        let known = try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: nil)
        if let file = known?.first { return file }
        do {
            let data: Data
            if let address = URL(string: place), ["http", "https"].contains(address.scheme?.lowercased()) {
                // Someone else's server gets nothing of the session's.
                var request = URLRequest(url: address)
                request.httpShouldHandleCookies = false
                data = try await URLSession.shared.data(for: request).0
            } else {
                data = try await Self.send(
                    Request(
                        method: "GET", path: "plugins/decisions/http/decision-image",
                        query: [
                            .init(name: "threadId", value: card.subject.id),
                            .init(name: "itemId", value: item.id),
                            .init(name: "index", value: String(index)),
                            .init(name: "v", value: String(posted)),
                        ]), session)
            }
            guard let suffix = Self.pictureSuffix(data) else { return nil }
            let title = item.options.flatMap { $0.indices.contains(index) ? $0[index] : nil }
            return try Self.keep(data, as: "\(title ?? "Picture \(index + 1)").\(suffix)", in: folder)
        } catch {
            return nil
        }
    }

    /// Nil for what isn't a picture the system knows.
    nonisolated static func pictureSuffix(_ data: Data) -> String? {
        CGImageSourceCreateWithData(data as CFData, nil)
            .flatMap(CGImageSourceGetType)
            .flatMap { UTType($0 as String)?.preferredFilenameExtension }
    }

    /// Its name is what the system shows above it.
    nonisolated static func keep(_ data: Data, as name: String, in folder: URL) throws -> URL {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appending(
            path: String(name.replacing(#/[/:\0]/#, with: "-").suffix(90)))
        try data.write(to: file, options: .atomic)
        return file
    }
}
