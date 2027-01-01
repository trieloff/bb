import CryptoKit
import Observation
import UIKit

/// The threads' covers. What was read stays on the device, so that a thread has its
/// colour and pictures from the start.
@MainActor
@Observable
final class ThreadCovers {
    private(set) var covers: [String: Cover] = [:]
    /// Whether the server lets the person choose.
    private(set) var canChoose = false
    /// Whether the server has none, as without the plugin.
    private(set) var isMissing = false

    @ObservationIgnored private var session: ServerSession?
    @ObservationIgnored private var folder: URL?
    @ObservationIgnored private var nextRead = ContinuousClock.now
    /// Those on show without one, until they're asked for, and those that were.
    @ObservationIgnored private var wanted: Set<String> = []
    @ObservationIgnored private var asked: Set<String> = []
    /// When each thread last had news.
    @ObservationIgnored private var attention: [String: Date] = [:]
    @ObservationIgnored private let images = NSCache<NSString, UIImage>()
    @ObservationIgnored private let thumbnails = NSCache<NSString, UIImage>()
    @ObservationIgnored private let textures = NSCache<NSString, UIImage>()
    @ObservationIgnored private let cuts = NSCache<NSString, CutSheets>()
    @ObservationIgnored private let line = DrawingLine()
    /// One of a kind at a time, whoever asks.
    @ObservationIgnored private var reading: [String: Task<UIImage?, Never>] = [:]

    /// The list is long, so it's only for threads that weren't opened yet; one that's
    /// opened is read by itself.
    private static let interval: Duration = .seconds(900)
    /// How long a server without covers isn't asked for them.
    private static let pause: Duration = .seconds(3600)
    /// How many pictures the device keeps.
    nonisolated private static let most = 400
    /// How many covers it keeps besides those of open threads.
    private static let mostSettled = 2000
    /// How many the plugin takes at a time.
    private static let mostAsked = 500
    nonisolated private static let list = "covers.json"

    init() {
        images.countLimit = 40
        // Some hundred on the sharpest screen.
        thumbnails.totalCostLimit = 24_000_000
        // What a few threads on a large screen need.
        textures.totalCostLimit = 48_000_000
        cuts.totalCostLimit = 48_000_000
    }

    func attach(_ session: ServerSession?) {
        self.session = session
        covers = [:]
        canChoose = false
        isMissing = false
        attention = [:]
        nextRead = .now
        wanted = []
        asked = []
        images.removeAllObjects()
        thumbnails.removeAllObjects()
        textures.removeAllObjects()
        cuts.removeAllObjects()
        reading.values.forEach { $0.cancel() }
        reading = [:]
        folder = (session?.profile.id).map(Self.folder)
        guard let folder else { return }
        let kept = try? JSONDecoder().decode(
            [Cover].self, from: Data(contentsOf: folder.appending(path: Self.list)))
        covers = Dictionary((kept ?? []).map { ($0.threadId, $0) }) { first, _ in first }
        Task { await Self.tidy(folder) }
    }

    static func forget(_ profileID: String) {
        try? FileManager.default.removeItem(at: folder(of: profileID))
    }

    nonisolated private static func folder(of profileID: String) -> URL {
        let name = profileID.addingPercentEncoding(withAllowedCharacters: .alphanumerics)
        return .cachesDirectory.appending(path: "thread-covers/\(name ?? "server")")
    }

    // MARK: - Reading

    /// Reads all covers again if it's time.
    func readAll() async {
        guard ContinuousClock.now >= nextRead else { return }
        nextRead = .now + Self.interval
        asked = []
        await read(nil)
    }

    /// Asks for the cover of a thread that's on show without one: a new one, or one that's
    /// settled, as the list of all has only the open ones. All of a screen are asked for at once.
    func want(_ threadID: String) {
        guard session != nil, canChoose, asked.insert(threadID).inserted else { return }
        wanted.insert(threadID)
        guard wanted.count == 1 else { return }
        Task {
            try? await Task.sleep(for: .milliseconds(100))
            let all = Array(wanted)
            wanted = []
            for start in stride(from: 0, to: all.count, by: Self.mostAsked) {
                await read(Array(all[start..<min(start + Self.mostAsked, all.count)]))
            }
        }
    }

    /// Reads a thread's, as when it's opened.
    func read(of threadID: String) async { await read([threadID]) }

    private struct Wanted: Encodable { let threadIds: [String]? }
    private struct Answer: Decodable { let covers: [Cover] }

    private func read(_ threadIDs: [String]?) async {
        guard let session else { return }
        do {
            let data = try await ThreadBoard.send(
                ThreadBoard.rpc("listCovers", Wanted(threadIds: threadIDs)), session)
            let read = try await Self.decoded(data)
            guard session === self.session else { return }
            canChoose = true
            isMissing = false
            take(read, isAll: threadIDs == nil)
        } catch {
            guard session === self.session, (error as? ThreadBoard.RequestFailure)?.isMissing == true
            else { return }
            isMissing = true
            nextRead = .now + Self.pause
        }
    }

    /// Reads those of threads that have answered since, for a new picture to be everywhere. The
    /// plugin copies it only after that.
    func follow(_ threads: [ThreadSummary]) {
        let before = attention
        attention = Dictionary(threads.map { ($0.id, $0.attentionAt) }) { first, _ in first }
        guard canChoose, !before.isEmpty else { return }
        let news = threads.filter { before[$0.id] != $0.attentionAt }.map(\.id)
        guard !news.isEmpty, let session else { return }
        Task {
            for wait in Self.copying {
                try? await Task.sleep(for: wait)
                guard session === self.session else { return }
                await read(news)
            }
        }
    }
    /// How long that takes, mostly and at worst.
    private static let copying: [Duration] = [.seconds(12), .seconds(60)]

    /// Keeps a picture that the app found itself.
    func learn(_ picture: Data, width: Double, height: Double, of cover: Cover) async {
        guard let folder else { return }
        let hash = SHA256.hash(data: picture).prefix(12).map { String(format: "%02x", $0) }.joined()
        await Self.write(picture, to: Self.file(of: hash, in: folder))
        guard folder == self.folder, isMissing else { return }
        var cover = cover
        cover.pictures = [.init(hash: hash, width: width, height: height, from: "shown")]
        take([cover], isAll: false)
    }

    @concurrent
    nonisolated private static func decoded(_ data: Data) async throws -> [Cover] {
        try PluginAnswer.result(Answer.self, data).covers
    }

    private func take(_ read: [Cover], isAll: Bool) {
        var covers = covers
        // A settled thread keeps its colour, though the list of all no longer has it.
        if isAll, covers.count > read.count + Self.mostSettled {
            let settled = Set(covers.keys).subtracting(read.map(\.threadId))
            for id in settled.prefix(settled.count - Self.mostSettled) { covers[id] = nil }
        }
        for cover in read { covers[cover.threadId] = cover }
        guard covers != self.covers else { return }
        self.covers = covers
        guard let folder else { return }
        Task { await Self.keep(Array(covers.values), in: folder) }
    }

    @concurrent
    nonisolated private static func keep(_ covers: [Cover], in folder: URL) async {
        guard let data = try? JSONEncoder().encode(covers) else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? data.write(to: folder.appending(path: list), options: .atomic)
    }

    // MARK: - Choosing

    private struct Choice: Encodable {
        let threadId: String
        /// Nil goes back to what bb picks; left out, it stays.
        let picture: String??
        let hue: Int??

        enum Key: CodingKey { case threadId, picture, hue }

        func encode(to encoder: any Encoder) throws {
            var values = encoder.container(keyedBy: Key.self)
            try values.encode(threadId, forKey: .threadId)
            if let picture { try values.encode(picture, forKey: .picture) }
            if let hue { try values.encode(hue, forKey: .hue) }
        }
    }

    /// Answers why it didn't work.
    func choose(picture: String?? = nil, hue: Int?? = nil, for threadID: String) async -> String? {
        struct Answer: Decodable {
            let ok: Bool
            let reason: String?
            let cover: Cover?
        }
        guard let session else { return "Can't reach bb." }
        do {
            let data = try await ThreadBoard.send(
                ThreadBoard.rpc("setCover", Choice(threadId: threadID, picture: picture, hue: hue)),
                session)
            let answer = try PluginAnswer.result(Answer.self, data)
            guard let cover = answer.cover else { return answer.reason ?? "That didn't work." }
            take([cover], isAll: false)
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    // MARK: - Pictures

    /// A picture no larger than `side`, in pixels.
    func image(_ hash: String, fitting side: Double) async -> UIImage? {
        await made("\(hash) \(Int(side))", in: images, of: [hash]) { files in
            guard let data = files.first else { return nil }
            return await PictureReader.image(in: data, fitting: side)?.preparedForDisplay()
        }
    }

    /// What stands for a thread among others: the picture, or else the drawing.
    /// - Parameter sight: whether it's in view, which goes first. Without one it counts as that.
    func thumbnail(_ need: ThreadTile.Need, for sight: DrawingLine.Sight? = nil) async -> UIImage? {
        switch need.look {
        case .picture(let hash):
            await made(need.name, in: thumbnails, of: [hash]) { files in
                files.first.flatMap { ProjectPictures.square($0, side: need.side, scale: need.scale) }
            }
        case .drawing(let art): await drawn(need.name, in: thumbnails, art, [], for: sight)
        }
    }

    /// The same if it's there already, to show it at once.
    func known(_ need: ThreadTile.Need) -> UIImage? { thumbnails.object(forKey: need.name as NSString) }

    /// A picture's file here, to look at closely.
    func file(of hash: String) async -> URL? {
        guard let session, let folder, await Self.data(of: hash, in: folder, session) != nil
        else { return nil }
        let file = Self.file(of: hash, in: folder)
        return FileManager.default.fileExists(atPath: file.path(percentEncoded: false)) ? file : nil
    }

    nonisolated static func file(of hash: String, in folder: URL) -> URL {
        folder.appending(path: "\(hash).jpg")
    }

    /// A thread's texture, with those of its pictures that are in it.
    func drawn(
        _ art: TextureArt, _ tiles: [SkyArt.Tile], for sight: DrawingLine.Sight? = nil
    ) async -> UIImage? {
        await drawn(Self.name(art, tiles), in: textures, art, tiles, for: sight)
    }

    private func drawn(
        _ name: String, in images: NSCache<NSString, UIImage>, _ art: TextureArt, _ tiles: [SkyArt.Tile],
        for sight: DrawingLine.Sight?
    ) async -> UIImage? {
        if let image = images.object(forKey: name as NSString) { return image }
        let session = session
        // Others don't wait in line for what the server has yet to send.
        guard let files = await Self.files(of: tiles.map(\.hash), in: folder, session) else { return nil }
        // A cache may be used from anywhere.
        nonisolated(unsafe) let cache = images
        let image = await line.draw(name, first: art.isBehindThread, for: sight) {
            let image = await SkyArt.image(art, of: Array(zip(tiles, files)))
            if let image { Self.keep(image, as: name, in: cache) }
            return image
        }
        return session === self.session ? image : nil
    }

    /// A drawing as sheets of paper. They wait in the same line, as they take twice as long.
    func sheets(of art: TextureArt, for sight: DrawingLine.Sight? = nil) async -> Sheets? {
        let name = "sheets \(art.name)"
        if let known = cuts.object(forKey: name as NSString) { return known.sheets }
        nonisolated(unsafe) let cache = cuts
        _ = await line.draw(name, for: sight) {
            guard let sheets = await Sheets.cut(art) else { return nil }
            cache.setObject(CutSheets(sheets), forKey: name as NSString, cost: sheets.cost)
            return nil
        }
        return cuts.object(forKey: name as NSString)?.sheets
    }

    /// For the cache, which only takes objects.
    private final class CutSheets {
        let sheets: Sheets
        init(_ sheets: Sheets) { self.sheets = sheets }
    }

    /// The same if it's there already, to show it at once.
    func known(_ art: TextureArt, _ tiles: [SkyArt.Tile]) -> UIImage? {
        textures.object(forKey: Self.name(art, tiles) as NSString)
    }

    private static func name(_ art: TextureArt, _ tiles: [SkyArt.Tile]) -> String {
        tiles.reduce(art.name) { "\($0) \($1.hash) \($1.frame)" }
    }

    /// - Parameter make: gets the files of all `hashes`.
    private func made(
        _ name: String, in images: NSCache<NSString, UIImage>, of hashes: [String],
        _ make: @escaping @Sendable ([Data]) async -> UIImage?
    ) async -> UIImage? {
        if let image = images.object(forKey: name as NSString) { return image }
        if let task = reading[name] { return await task.value }
        let (session, folder) = (session, folder)
        let task = Task<UIImage?, Never> {
            guard let files = await Self.files(of: hashes, in: folder, session) else { return nil }
            return await make(files)
        }
        reading[name] = task
        let image = await task.value
        guard session === self.session else { return nil }
        reading[name] = nil
        if let image { Self.keep(image, as: name, in: images) }
        return image
    }

    nonisolated private static func keep(_ image: UIImage, as name: String, in images: NSCache<NSString, UIImage>) {
        let cost = (image.cgImage?.bytesPerRow ?? 0) * (image.cgImage?.height ?? 0)
        images.setObject(image, forKey: name as NSString, cost: cost)
    }

    /// Nil if one is missing.
    private static func files(of hashes: [String], in folder: URL?, _ session: ServerSession?) async -> [Data]? {
        var files: [Data] = []
        for hash in hashes {
            guard let session, let folder, let data = await data(of: hash, in: folder, session) else { return nil }
            files.append(data)
        }
        return files
    }

    /// From the folder, or else from the server.
    @concurrent
    nonisolated static func data(
        of hash: String, in folder: URL, _ session: ServerSession
    ) async -> Data? {
        // It becomes the name of a file.
        guard !hash.isEmpty, hash.allSatisfy(\.isHexDigit) else { return nil }
        let file = file(of: hash, in: folder)
        if let kept = try? Data(contentsOf: file) { return kept }
        let call = ThreadBoard.Request(
            method: "GET", path: "plugins/decisions/http/cover-picture",
            query: [URLQueryItem(name: "hash", value: hash)])
        guard let data = try? await ThreadBoard.send(call, session) else { return nil }
        await write(data, to: file)
        return data
    }

    @concurrent
    nonisolated private static func write(_ data: Data, to file: URL) async {
        try? FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic)
    }

    /// Lets go of the pictures that came first when there are too many.
    @concurrent
    nonisolated private static func tidy(_ folder: URL) async {
        let files =
            (try? FileManager.default.contentsOfDirectory(
                at: folder, includingPropertiesForKeys: [.creationDateKey])) ?? []
        let pictures = files.filter { $0.pathExtension == "jpg" }
        guard pictures.count > most else { return }
        let dated = pictures.map {
            ($0, (try? $0.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast)
        }
        for (file, _) in dated.sorted(by: { $0.1 > $1.1 }).dropFirst(most * 3 / 4) {
            try? FileManager.default.removeItem(at: file)
        }
    }
}

extension TextureArt {
    /// Whether it lies behind the thread one reads.
    fileprivate var isBehindThread: Bool { place != .tile && place != .open }
}

extension UIImage {
    @concurrent
    fileprivate func preparedForDisplay() async -> UIImage { await byPreparingForDisplay() ?? self }
}
