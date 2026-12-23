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
            let title = item.options.flatMap { $0.indices.contains(index) ? $0[index] : nil }
            return try Self.keep(data, as: title ?? "Picture \(index + 1)", in: folder)
        } catch {
            return nil
        }
    }

    /// Its name is what the system shows above the picture.
    nonisolated private static func keep(_ data: Data, as title: String, in folder: URL) throws -> URL? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
            let type = CGImageSourceGetType(source).flatMap({ UTType($0 as String) }),
            let suffix = type.preferredFilenameExtension
        else { return nil }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = title.replacing(#/[/:\0]/#, with: "-").prefix(80)
        let file = folder.appending(path: "\(name).\(suffix)")
        try data.write(to: file, options: .atomic)
        return file
    }
}
