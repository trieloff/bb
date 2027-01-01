import Foundation
import ImageIO
import UniformTypeIdentifiers

/// The pictures of what a question on a card is about, and its recordings, and where they come from.
struct QuestionPictures: Hashable, Sendable {
    let threadID, itemID: String
    /// When the card came.
    let posted: Date
    let images: [Attention.Entry.ContextImage]

    /// Those to look at, and those to listen to, by their places.
    var pictured: [Int] { images.indices.filter { images[$0].showing != .recording } }
    var recordings: [Int] { images.indices.filter { images[$0].showing == .recording } }

    fileprivate var withPictures: Self? { pictured.isEmpty ? nil : self }
    fileprivate var withRecordings: Self? { recordings.isEmpty ? nil : self }
}

extension Attention.Entry {
    /// Nil where there are none to look at.
    var questionPictures: QuestionPictures? { questionMedia?.withPictures }
    /// Nil where there are none to listen to.
    var questionRecordings: QuestionPictures? { questionMedia?.withRecordings }

    /// Nil where there's neither.
    var questionMedia: QuestionPictures? {
        guard case .card(let itemID) = source, !contextImages.isEmpty else { return nil }
        return .init(threadID: threadID, itemID: itemID, posted: since, images: contextImages)
    }
}

extension DecisionInbox.Card {
    func questionPictures(of item: Item) -> QuestionPictures? { questionMedia(of: item)?.withPictures }
    func questionRecordings(of item: Item) -> QuestionPictures? { questionMedia(of: item)?.withRecordings }

    private func questionMedia(of item: Item) -> QuestionPictures? {
        guard let images = item.contextImages, !images.isEmpty else { return nil }
        return .init(threadID: subject.id, itemID: item.id, posted: subject.date, images: images)
    }
}

extension DecisionInbox.Card.Item {
    /// What the picture of an option is.
    func showing(_ index: Int) -> Showing {
        if let kinds, kinds.indices.contains(index), let kind = kinds[index] { return kind }
        return images.flatMap { $0.indices.contains(index) ? Showing(onCard: $0[index]) : nil } ?? .picture
    }

    func seconds(_ index: Int) -> Double? {
        lengths.flatMap { $0.indices.contains(index) ? $0[index] : nil }
    }
}

extension DecisionInbox.Card {
    /// With what the queue says of its films, models and recordings, as the card itself doesn't: the same one
    /// has to be the same in the Inbox and in its thread.
    func telling(_ entries: [Attention.Entry]) -> Self {
        guard items.contains(where: { $0.images != nil || $0.contextImages != nil }) else { return self }
        let known = entries.filter { $0.threadID == subject.id && $0.isOnCard }
        guard !known.isEmpty else { return self }
        return Self(
            subject: subject, summary: summary,
            items: items.map { item in
                guard let entry = known.first(where: { $0.source == .card(itemID: item.id) }) else { return item }
                var item = item
                // Another card may have the same ids.
                if let images = item.images, images == entry.options.map({ $0.image ?? "" }) {
                    item.kinds = entry.options.map(\.kind)
                    item.lengths = entry.options.map(\.seconds)
                }
                if item.contextImages?.map(\.image) == entry.contextImages.map(\.image) {
                    item.contextImages = entry.contextImages
                }
                return item
            })
    }
}

/// The pictures, films, models and recordings of a question and of its options, as files.
extension ThreadBoard {
    /// Where a card has a picture.
    enum CardPicture: Hashable, Sendable {
        case option(Int)
        case context(Int)
    }

    /// One of them, with all there is to know to get it.
    struct CardItem: Hashable, Sendable {
        /// An address, or a file on the thread's machine.
        let address: String
        let place: CardPicture
        let showing: Showing
        /// What its file is called; nil for its number.
        var title: String?
        /// How long a recording is, if that's known.
        var seconds: Double?
        let itemID, threadID: String
        /// A new card has the same ids for its items again.
        let posted: Date

        /// Where the device keeps it.
        var name: String {
            let (kind, index) =
                switch place {
                case .option(let index): ("option", index)
                case .context(let index): ("context", index)
                }
            return "\(threadID)-\(itemID)-\(ThreadBoard.version(posted))/\(kind)-\(index)"
        }

        fileprivate var fileName: String {
            let number =
                switch place {
                case .option(let index), .context(let index): index + 1
                }
            return title ?? "\(showing.title("")) \(number)"
        }

        fileprivate var request: Request {
            ThreadBoard.request(for: place, of: itemID, in: threadID, posted: posted)
        }
    }

    /// One as a picture: itself, or the still of a film or a model. Nil for one that can't be
    /// had, or isn't a picture the system knows.
    func picture(
        _ index: Int, of item: DecisionInbox.Card.Item, on card: DecisionInbox.Card
    ) async -> URL? {
        guard let item = Self.item(index, of: item, on: card) else { return nil }
        return await still(of: item)?.file
    }

    static func item(
        _ index: Int, of item: DecisionInbox.Card.Item, on card: DecisionInbox.Card
    ) -> CardItem? {
        guard let address = item.images.flatMap({ $0.indices.contains(index) ? $0[index] : nil })
        else { return nil }
        let title = item.options.flatMap { $0.indices.contains(index) ? $0[index] : nil }
        return .init(
            address: address, place: .option(index), showing: item.showing(index), title: title,
            seconds: item.seconds(index), itemID: item.id, threadID: card.subject.id, posted: card.subject.date)
    }

    static func item(_ index: Int, of entry: Attention.Entry) -> CardItem? {
        guard case .card(let itemID) = entry.source, entry.options.indices.contains(index),
            let address = entry.options[index].image
        else { return nil }
        let option = entry.options[index]
        return .init(
            address: address, place: .option(index), showing: option.showing, title: option.title,
            seconds: option.seconds, itemID: itemID, threadID: entry.threadID, posted: entry.since)
    }

    static func item(_ index: Int, of question: QuestionPictures) -> CardItem? {
        guard question.images.indices.contains(index) else { return nil }
        let image = question.images[index]
        return .init(
            address: image.image, place: .context(index), showing: image.showing,
            title: image.showing == .recording ? image.title : nil, seconds: image.seconds, itemID: question.itemID,
            threadID: question.threadID, posted: question.posted)
    }

    /// The file itself, however large it is; nil for one that can't be had.
    func file(of item: CardItem?) async -> URL? {
        guard let item, case .there(let file, _) = await fate(of: item, isAsked: true) else { return nil }
        return file
    }

    /// How one looks in small; nil for a picture that can't be had. Of a film or a model there may
    /// be only its sign, and a recording has no looks.
    func still(of item: CardItem) async -> Still? {
        guard item.showing != .recording else { return nil }
        guard item.showing != .picture else {
            guard case .there(let file, let shape) = await fate(of: item, isAsked: false) else { return nil }
            return Still(file: file, shape: shape)
        }
        guard let session else { return nil }
        let key = Stills.Key(profileID: session.profile.id, name: item.name)
        if let kept = await Stills.kept(key) { return kept }
        if let still = await servedStill(of: item, session) { return still }
        guard case .there(let file, _) = await fate(of: item, isAsked: false) else {
            return Still(shape: item.showing.shape)
        }
        return await Stills.make(of: file, item.showing, as: key)
    }

    /// Of a film the server draws one, which is a lot less to get.
    private func servedStill(of item: CardItem, _ session: ServerSession) async -> Still? {
        guard item.showing == .film, Self.webRequest(for: item.address) == nil else { return nil }
        let folder = Self.folder(for: item.name + "-still")
        if let file = Self.file(in: folder) { return await Self.still(in: file) }
        let request = Self.request(
            for: item.place, of: item.itemID, in: item.threadID, posted: item.posted, isStill: true)
        guard let data = try? await Self.send(request, session), let suffix = Self.pictureSuffix(data),
            let file = try? Self.keep(data, as: "Still.\(suffix)", in: folder)
        else { return nil }
        return await Self.still(in: file)
    }

    private static func still(in file: URL) async -> Still? {
        await PictureReader.shape(of: file).map { Still(file: file, shape: $0) }
    }

    private static func folder(for name: String) -> URL { .temporaryDirectory.appending(path: "decisions/\(name)") }

    private static func file(in folder: URL) -> URL? {
        try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).first
    }

    /// - Parameter isAsked: whether the person asked for just this one. A large film or model
    ///   waits for that.
    func fate(of item: CardItem, isAsked: Bool) async -> PictureFates.Fate {
        guard let session else { return .unreachable }
        let folder = Self.folder(for: item.name)
        do {
            if let file = Self.file(in: folder) { return await Self.fate(of: file, item.showing) }
            if item.showing == .picture {
                let data: Data
                if let request = Self.webRequest(for: item.address) {
                    data = try await URLSession.shared.data(for: request).0
                } else {
                    data = try await Self.send(item.request, session)
                }
                guard let (data, suffix) = await Self.readable(data) else { return .gone }
                return await Self.fate(of: try Self.keep(data, as: "\(item.fileName).\(suffix)", in: folder), .picture)
            }
            return .there(try await largeFile(of: item, isAsked: isAsked), shape: item.showing.shape)
        } catch let large as LargeFile.Waits {
            return .waits(large.bytes)
        } catch let failure as RequestFailure where (400..<500).contains(failure.status) {
            return .gone
        } catch {
            return .unreachable
        }
    }

    /// What brings a model's file for its tile; nil for anything else, or one that can't be drawn.
    func model(_ item: CardItem?, _ still: Still?) -> (() async -> URL?)? {
        guard let item, item.showing == .model, still?.file != nil else { return nil }
        return { try? await self.largeFile(of: item, isAsked: false) }
    }

    /// A film, a model or a recording, which goes straight to its file.
    func largeFile(of item: CardItem, isAsked: Bool) async throws -> URL {
        guard let session else { throw URLError(.userAuthenticationRequired) }
        let folder = Self.folder(for: item.name)
        if let file = Self.file(in: folder) { return file }
        let request: URLRequest =
            if let request = Self.webRequest(for: item.address) {
                request
            } else {
                await Self.urlRequest(for: item.request, session)
            }
        let (file, type) = try await LargeFile.fetch(request, isAsked: isAsked)
        let suffix = item.showing.ending(of: item.address, type: type, start: Self.start(of: file))
        return try Self.keep(file, as: "\(item.fileName).\(suffix)", in: folder)
    }

    private static func start(of file: URL) -> Data {
        guard let handle = try? FileHandle(forReadingFrom: file) else { return Data() }
        defer { try? handle.close() }
        return (try? handle.read(upToCount: 4)) ?? Data()
    }

    private static func fate(of file: URL, _ showing: Showing) async -> PictureFates.Fate {
        guard showing == .picture else { return .there(file, shape: showing.shape) }
        return await PictureReader.shape(of: file).map { .there(file, shape: $0) } ?? .gone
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
        for picture: CardPicture, of itemID: String, in threadID: String, posted date: Date,
        isStill: Bool = false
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
            ] + (isStill ? [.init(name: "still", value: "1")] : []))
    }

    fileprivate nonisolated static func version(_ date: Date) -> Int { Int(date.timeIntervalSince1970 * 1000) }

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

    /// The same for one that came as a file.
    nonisolated static func keep(_ file: URL, as name: String, in folder: URL) throws -> URL {
        let place = try keep(Data(), as: name, in: folder)
        return try FileManager.default.replaceItemAt(place, withItemAt: file) ?? place
    }
}
