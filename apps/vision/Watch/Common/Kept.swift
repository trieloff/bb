import Foundation

/// What the server said last, for the app to begin with and for the widget when it
/// gets no answer. It stays on the watch, in the folder both share.
struct Kept: Sendable {
    enum Item: String, CaseIterable, Sendable {
        case queue, coordinators, work
        /// What the person said that didn't get to the server.
        case unsent
    }

    struct Piece: Sendable {
        let data: Data
        /// When it was read.
        let time: Date
    }

    private let folder: URL

    init(folder: URL) { self.folder = folder }

    static let shared: Kept = {
        let files = FileManager.default
        let group = AppGroup.id.flatMap {
            files.containerURL(forSecurityApplicationGroupIdentifier: $0)
        }
        return Kept(folder: (group ?? .cachesDirectory).appending(path: "kept"))
    }()

    private func file(_ item: Item) -> URL { folder.appending(path: "\(item.rawValue).json") }

    func read(_ item: Item) -> Piece? {
        let file = file(item)
        guard let data = try? Data(contentsOf: file),
            let time = try? file.resourceValues(forKeys: [.contentModificationDateKey])
                .contentModificationDate
        else { return nil }
        return Piece(data: data, time: time)
    }

    func write(_ data: Data, as item: Item) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? data.write(
            to: file(item), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    func remove(_ item: Item) { try? FileManager.default.removeItem(at: file(item)) }

    /// Of a server that's gone.
    func clear() { try? FileManager.default.removeItem(at: folder) }

    var attention: Attention? {
        read(.queue).flatMap { try? PluginAnswer.result(Attention.self, $0.data) }
    }

    var water: Water? { read(.work).flatMap { try? ServerLink.water(in: $0.data) } }

    var coordinators: [ServerLink.Coordinator] {
        read(.coordinators).flatMap { try? ServerLink.coordinators(in: $0.data) } ?? []
    }
}
