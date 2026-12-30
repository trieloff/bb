import Foundation

/// Finds the last picture in a thread, for a server without covers. With the Decisions plugin
/// it's the plugin that does.
@MainActor
final class PictureFinder {
    /// What there was in a thread as of its last news.
    private struct Find: Codable {
        var date: Date
        /// Where it's from; nil if there was none.
        var source: String?
    }

    private var finds: [String: Find] = [:]
    private var folder: URL?
    private var engine: TimelineEngine?
    private var reading: Set<String> = []
    /// One thread is read after the other, as each is much to read.
    private var last: Task<Void, Never>?

    /// As large as those the plugin keeps.
    private static let side = 900.0
    /// How far back to look the first time, and once there was a look.
    private static let turns = (first: 20, next: 3)
    /// How many threads are remembered.
    private static let most = 200

    // MARK: - What the device has

    func attach(_ profileID: String?) {
        finds = [:]
        reading = []
        last?.cancel()
        last = nil
        folder = profileID.map(Self.folder)
        guard let folder else { return }
        finds =
            (try? JSONDecoder().decode(
                [String: Find].self, from: Data(contentsOf: folder.appending(path: Self.list)))) ?? [:]
    }

    static func forget(_ profileID: String) {
        try? FileManager.default.removeItem(at: folder(of: profileID))
    }

    private static let list = "list.json"

    private static func folder(of profileID: String) -> URL {
        let name = profileID.addingPercentEncoding(withAllowedCharacters: .alphanumerics)
        return .cachesDirectory.appending(path: "found-pictures/\(name ?? "server")")
    }

    private func remember(_ find: Find, of threadID: String) {
        finds[threadID] = find
        for old in finds.sorted(by: { $0.value.date > $1.value.date }).dropFirst(Self.most) {
            finds[old.key] = nil
        }
        guard let folder, let data = try? JSONEncoder().encode(finds) else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? data.write(to: folder.appending(path: Self.list), options: .atomic)
    }

    // MARK: - What the server has

    /// - Parameter cover: what the thread has so far.
    func find(
        in thread: ThreadSummary, _ cover: Cover, for covers: ThreadCovers, _ session: ServerSession
    ) async {
        // The system may have cleared the picture.
        if cover.pictures.isEmpty, finds[thread.id]?.source != nil { finds[thread.id] = nil }
        guard finds[thread.id]?.date != thread.attentionAt, reading.insert(thread.id).inserted
        else { return }
        let before = last
        let task = Task {
            await before?.value
            guard !Task.isCancelled else { return }
            await look(in: thread, cover, for: covers, session)
        }
        last = task
        await task.value
        reading.remove(thread.id)
    }

    private func look(
        in thread: ThreadSummary, _ cover: Cover, for covers: ThreadCovers, _ session: ServerSession
    ) async {
        let known = finds[thread.id]
        let turns = known == nil ? Self.turns.first : Self.turns.next
        let call = ThreadBoard.Request(
            method: "GET", path: "threads/\(thread.id)/timeline",
            query: [
                URLQueryItem(name: "segmentLimit", value: "\(turns)"),
                URLQueryItem(name: "deferContent", value: "true"),
            ])
        guard let engine = try? engine ?? TimelineEngine() else { return }
        self.engine = engine
        guard let data = try? await ThreadBoard.send(call, session),
            let sources = try? await engine.pictures(String(decoding: data, as: UTF8.self)),
            !Task.isCancelled
        else { return }
        var find = Find(date: thread.attentionAt, source: known?.source)
        // One whose file is gone leaves its place to the one before.
        for source in sources {
            if source == known?.source { break }
            guard
                let picture = try? await ThreadBoard.content(
                    of: source, threadID: thread.id, projectID: thread.projectID, session),
                let image = await PictureReader.image(in: picture, fitting: Self.side),
                let copy = image.jpegData(compressionQuality: 0.8)
            else { continue }
            guard !Task.isCancelled else { return }
            await covers.learn(copy, width: image.size.width, height: image.size.height, of: cover)
            find.source = source.hasPrefix("data:") ? "data:" : source
            break
        }
        guard !Task.isCancelled else { return }
        remember(find, of: thread.id)
    }
}
