import Foundation
import ImageIO
import UniformTypeIdentifiers

/// The pictures of what a question on a card is about, and where they come from.
struct QuestionPictures: Hashable, Sendable {
    let threadID, itemID: String
    /// When the card came.
    let posted: Date
    let images: [Attention.Entry.ContextImage]
}

extension Attention.Entry {
    /// Nil where there are none.
    var questionPictures: QuestionPictures? {
        guard case .card(let itemID) = source, !contextImages.isEmpty else { return nil }
        return .init(threadID: threadID, itemID: itemID, posted: since, images: contextImages)
    }
}

extension DecisionInbox.Card {
    func questionPictures(of item: Item) -> QuestionPictures? {
        guard let images = item.contextImages, !images.isEmpty else { return nil }
        return .init(threadID: subject.id, itemID: item.id, posted: subject.date, images: images)
    }
}

/// The pictures of a question and of its options, as files the system can show.
extension ThreadBoard {
    /// Where a card has a picture.
    enum CardPicture: Equatable, Sendable {
        case option(Int)
        case context(Int)
    }

    /// Nil for one that can't be had, or isn't a picture the system knows.
    func picture(
        _ index: Int, of item: DecisionInbox.Card.Item, on card: DecisionInbox.Card
    ) async -> URL? {
        guard let place = item.images.flatMap({ $0.indices.contains(index) ? $0[index] : nil })
        else { return nil }
        let title = item.options.flatMap { $0.indices.contains(index) ? $0[index] : nil }
        return await picture(
            place, .option(index), named: title, of: item.id, in: card.subject.id, posted: card.subject.date)
    }

    func picture(_ index: Int, of entry: Attention.Entry) async -> URL? {
        guard case .card(let itemID) = entry.source, entry.options.indices.contains(index),
            let place = entry.options[index].image
        else { return nil }
        return await picture(
            place, .option(index), named: entry.options[index].title, of: itemID, in: entry.threadID,
            posted: entry.since)
    }

    func picture(_ index: Int, of question: QuestionPictures) async -> URL? {
        guard question.images.indices.contains(index) else { return nil }
        return await picture(
            question.images[index].image, .context(index), named: nil, of: question.itemID,
            in: question.threadID, posted: question.posted)
    }

    private func picture(
        _ place: String, _ picture: CardPicture, named title: String?, of itemID: String,
        in threadID: String, posted date: Date
    ) async -> URL? {
        guard let session else { return nil }
        let (kind, index) =
            switch picture {
            case .option(let index): ("option", index)
            case .context(let index): ("context", index)
            }
        // A new card has the same ids for its items again.
        let folder = URL.temporaryDirectory.appending(
            path: "decisions/\(threadID)-\(itemID)-\(Self.version(date))/\(kind)-\(index)")
        let known = try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: nil)
        if let file = known?.first { return file }
        do {
            let data: Data
            if let request = Self.webRequest(for: place) {
                data = try await URLSession.shared.data(for: request).0
            } else {
                data = try await Self.send(
                    Self.request(for: picture, of: itemID, in: threadID, posted: date), session)
            }
            guard let (data, suffix) = await Self.readable(data) else { return nil }
            return try Self.keep(data, as: "\(title ?? "Picture \(index + 1)").\(suffix)", in: folder)
        } catch {
            return nil
        }
    }

    /// For one on the web. Someone else's server gets nothing of the session's.
    nonisolated static func webRequest(for place: String) -> URLRequest? {
        guard let address = URL(string: place), ["http", "https"].contains(address.scheme?.lowercased())
        else { return nil }
        var request = URLRequest(url: address)
        request.httpShouldHandleCookies = false
        return request
    }

    /// For a file, which only the plugin can read.
    nonisolated static func request(
        for picture: CardPicture, of itemID: String, in threadID: String, posted date: Date
    ) -> Request {
        let place: URLQueryItem =
            switch picture {
            case .option(let index): .init(name: "index", value: String(index))
            case .context(let index): .init(name: "contextIndex", value: String(index))
            }
        return Request(
            method: "GET", path: "plugins/decisions/http/decision-image",
            query: [
                .init(name: "threadId", value: threadID), .init(name: "itemId", value: itemID), place,
                .init(name: "v", value: String(version(date))),
            ])
    }

    private nonisolated static func version(_ date: Date) -> Int { Int(date.timeIntervalSince1970 * 1000) }

    /// The picture and its file's ending, with an SVG drawn; nil if it can't be shown.
    static func readable(_ data: Data) async -> (Data, String)? {
        if let suffix = pictureSuffix(data) { return (data, suffix) }
        // An icon that's asked about may be as low as a badge.
        guard DrawnPicture.isDrawing(data), let drawn = try? await DrawnPicture.png(of: data, least: 1)
        else { return nil }
        return (drawn, "png")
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
