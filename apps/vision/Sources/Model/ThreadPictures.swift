import Observation
import UIKit

/// The last picture in each thread, small, for its row. What was found stays on the
/// device, for the rows to have it from the start.
@MainActor
@Observable
final class ThreadPictures {
    private(set) var images: [String: UIImage] = [:]

    /// What there was in a thread as of its last news.
    private struct Find: Codable {
        var date: Date
        /// Where it's from; nil if there was none.
        var source: String?
    }

    @ObservationIgnored private var finds: [String: Find] = [:]
    @ObservationIgnored private var folder: URL?
    @ObservationIgnored private var reading: Set<String> = []
    /// One thread is read after the other, as each is much to read.
    @ObservationIgnored private var last: Task<Void, Never>?

    /// Enough to fill the place in a row, at any scale.
    private static let side = 320.0
    /// How far back to look the first time, and once there was a look.
    private static let turns = (first: 20, next: 3)
    /// How many threads are remembered.
    private static let most = 200

    // MARK: - What the device has

    func attach(_ profileID: String?) {
        images = [:]
        finds = [:]
        reading = []
        last?.cancel()
        last = nil
        folder = profileID.map(Self.folder)
        guard let folder else { return }
        finds =
            (try? JSONDecoder().decode(
                [String: Find].self, from: Data(contentsOf: folder.appending(path: Self.list)))) ?? [:]
        let known = finds.filter { $0.value.source != nil }.map(\.key)
        Task {
            let kept = await Self.kept(known, in: folder)
            guard folder == self.folder else { return }
            images.merge(kept) { new, _ in new }
        }
    }

    static func forget(_ profileID: String) {
        try? FileManager.default.removeItem(at: folder(of: profileID))
    }

    private static let list = "list.json"

    private static func folder(of profileID: String) -> URL {
        let name = profileID.addingPercentEncoding(withAllowedCharacters: .alphanumerics)
        return .cachesDirectory.appending(path: "thread-pictures/\(name ?? "server")")
    }

    @concurrent
    private static func kept(_ threadIDs: [String], in folder: URL) async -> [String: UIImage] {
        var images: [String: UIImage] = [:]
        for id in threadIDs {
            images[id] = UIImage(contentsOfFile: folder.appending(path: "\(id).jpg").path)?
                .preparingForDisplay()
        }
        return images
    }

    private func remember(_ find: Find, of threadID: String) {
        finds[threadID] = find
        if finds.count > Self.most {
            for old in finds.sorted(by: { $0.value.date > $1.value.date }).dropFirst(Self.most) {
                finds[old.key] = nil
                if let folder {
                    try? FileManager.default.removeItem(at: folder.appending(path: "\(old.key).jpg"))
                }
            }
        }
        guard let folder, let data = try? JSONEncoder().encode(finds) else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? data.write(to: folder.appending(path: Self.list), options: .atomic)
    }

    // MARK: - What the server has

    func read(of thread: ThreadSummary, _ session: ServerSession, _ engine: TimelineEngine) async {
        guard finds[thread.id]?.date != thread.attentionAt, reading.insert(thread.id).inserted
        else { return }
        let before = last
        let task = Task {
            await before?.value
            guard !Task.isCancelled else { return }
            await find(in: thread, session, engine)
        }
        last = task
        await task.value
        reading.remove(thread.id)
    }

    private func find(
        in thread: ThreadSummary, _ session: ServerSession, _ engine: TimelineEngine
    ) async {
        let known = finds[thread.id]
        let turns = known == nil ? Self.turns.first : Self.turns.next
        let call = ThreadBoard.Request(
            method: "GET", path: "threads/\(thread.id)/timeline",
            query: [
                URLQueryItem(name: "segmentLimit", value: "\(turns)"),
                URLQueryItem(name: "deferContent", value: "true"),
            ])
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
                let image = await PictureReader.image(in: picture, fitting: Self.side)
            else { continue }
            guard !Task.isCancelled else { return }
            images[thread.id] = image
            find.source = source.hasPrefix("data:") ? "data:" : source
            if let folder {
                await Self.keep(image, as: folder.appending(path: "\(thread.id).jpg"))
            }
            break
        }
        guard !Task.isCancelled else { return }
        remember(find, of: thread.id)
    }

    @concurrent
    private static func keep(_ image: UIImage, as file: URL) async {
        try? FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? image.jpegData(compressionQuality: 0.8)?.write(to: file, options: .atomic)
    }
}
