import CryptoKit
import Foundation
import UIKit

/// What came of asking for a diagram.
enum DiagramAnswer: Equatable, Sendable {
    case drawn(Diagram)
    /// It can't be drawn, and why.
    case refused(String)
    /// There's nobody who could, or no way there. Then there's only its source.
    case absent
}

/// Asks the plugin `fmc` for diagrams, and keeps what it said: for as long as the app runs, and on
/// the device, so that a thread that opens again has them at once and at their size.
@MainActor
final class DiagramStore {
    static let shared = DiagramStore()

    typealias Send = @Sendable (ThreadBoard.Request) async throws -> Data

    private struct Key: Hashable {
        let server, dot: String
        let fonts: DiagramFonts
    }

    /// How large each was, which has to be known before anything is read.
    private struct Rooms: Codable { var sizes: [String: [Double]] = [:] }

    /// How many are kept, and for how long: a newer plugin may lay them out better.
    private nonisolated static let (most, age) = (200, TimeInterval(7 * 24 * 3600))
    /// How long a server without the plugin isn't asked again.
    private static let pause = TimeInterval(300)

    private var known: [Key: DiagramAnswer] = [:]
    private var going: [Key: Task<DiagramAnswer?, Never>] = [:]
    private var rooms: [String: Rooms] = [:]
    private var missing: [String: Date] = [:]
    private let folder: URL

    init(folder: URL = .cachesDirectory.appending(path: "diagrams")) { self.folder = folder }

    /// What's here already.
    func known(_ dot: String, at server: String, in fonts: DiagramFonts) -> DiagramAnswer? {
        known[Key(server: server, dot: dot, fonts: fonts)]
    }

    /// How large it was the last time.
    func room(for dot: String, at server: String) -> CGSize? {
        if rooms[server] == nil {
            rooms[server] =
                (try? JSONDecoder().decode(Rooms.self, from: Data(contentsOf: Self.list(in: place(of: server))))) ?? .init()
        }
        guard let size = rooms[server]?.sizes[Self.name(of: Data(dot.utf8))], size.count == 2 else { return nil }
        return CGSize(width: size[0], height: size[1])
    }

    /// - Returns: nil if the server didn't answer. It may another time.
    func answer(_ dot: String, at server: String, in fonts: DiagramFonts, _ send: @escaping Send) async -> DiagramAnswer? {
        let key = Key(server: server, dot: dot, fonts: fonts)
        if let known = known[key] { return known }
        if let missing = missing[server], missing.timeIntervalSinceNow > -Self.pause { return DiagramAnswer.absent }
        // Whoever asked first may be gone before it's here.
        let task = going[key] ?? Task { [place = place(of: server)] in await Self.fetch(dot, fonts, place, send) }
        going[key] = task
        let answer = await task.value
        going[key] = nil
        switch answer {
        case DiagramAnswer.absent?: missing[server] = .now
        case .drawn(let diagram)?:
            missing[server] = nil
            remember(diagram.box.size, of: dot, at: server)
            known[key] = answer
        case .refused?: known[key] = answer
        case nil: break
        }
        return answer
    }

    func forget(_ server: String) {
        (rooms[server], missing[server]) = (nil, nil)
        known = known.filter { $0.key.server != server }
        try? FileManager.default.removeItem(at: place(of: server))
    }

    private func remember(_ size: CGSize, of dot: String, at server: String) {
        guard room(for: dot, at: server) != size else { return }
        var all = rooms[server] ?? .init()
        while all.sizes.count >= 2 * Self.most, let one = all.sizes.keys.first { all.sizes[one] = nil }
        all.sizes[Self.name(of: Data(dot.utf8))] = [size.width, size.height]
        rooms[server] = all
        let place = place(of: server)
        try? FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
        try? JSONEncoder().encode(all).write(to: Self.list(in: place), options: .atomic)
    }

    // MARK: - Off the main thread

    private struct Input: Encodable {
        let dot: String
        let widths: DiagramWidths
    }

    private struct Output: Decodable {
        let diagram: Diagram?
        let why: String?
    }

    nonisolated static func request(_ dot: String, in fonts: DiagramFonts) throws -> ThreadBoard.Request {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return .init(
            method: "POST", path: "plugins/fmc/rpc/draw",
            body: try encoder.encode(Input(dot: dot, widths: DiagramWidths(of: dot, in: fonts))))
    }

    nonisolated static func read(_ data: Data) throws -> DiagramAnswer {
        let output = try PluginAnswer.result(Output.self, data)
        return output.diagram.map(DiagramAnswer.drawn) ?? .refused(output.why?.trimmed ?? "This can’t be drawn")
    }

    @concurrent
    private static func fetch(
        _ dot: String, _ fonts: DiagramFonts, _ folder: URL, _ send: @escaping Send
    ) async -> DiagramAnswer? {
        guard let request = try? request(dot, in: fonts), let body = request.body else { return DiagramAnswer.absent }
        // The widths are in it, so another font is another one.
        let file = folder.appending(path: "\(name(of: body)).json")
        let date = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        if let date, date.timeIntervalSinceNow > -age, let data = try? Data(contentsOf: file),
            let answer = try? read(data)
        {
            return answer
        }
        do {
            let data = try await send(request)
            let answer = try read(data)
            if case .drawn = answer { keep(data, in: file) }
            return answer
        } catch let failure as ThreadBoard.RequestFailure where (400..<500).contains(failure.status) {
            // No such plugin, or one that doesn't draw for others.
            return failure.isMissing ? DiagramAnswer.absent : nil
        } catch is DecodingError {
            return DiagramAnswer.absent
        } catch {
            return nil
        }
    }

    private nonisolated static func keep(_ data: Data, in file: URL) {
        let folder = file.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic)
        let all = (try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        guard all.count > most else { return }
        let dated = all.filter { $0 != list(in: folder) }.map {
            ($0, (try? $0.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast)
        }
        for (old, _) in dated.sorted(by: { $0.1 < $1.1 }).prefix(all.count - most) {
            try? FileManager.default.removeItem(at: old)
        }
    }

    private func place(of server: String) -> URL {
        folder.appending(path: server.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "server")
    }

    private nonisolated static func list(in folder: URL) -> URL { folder.appending(path: "rooms") }

    /// Short, and another for each.
    nonisolated static func name(of data: Data) -> String {
        SHA256.hash(data: data).prefix(16).map { String(format: "%02x", $0) }.joined()
    }
}

/// The pictures of diagrams in threads. Each is painted once for its size, scale and look.
@MainActor
enum DiagramPictures {
    struct Need: Hashable {
        let dot: String
        let size: CGSize
        let scale: Double
        let look: DiagramLook
    }

    private final class Name: NSObject {
        let need: Need
        init(_ need: Need) { self.need = need }
        override var hash: Int { need.hashValue }
        override func isEqual(_ other: Any?) -> Bool { (other as? Name)?.need == need }
    }

    private static let known: NSCache<Name, UIImage> = {
        let cache = NSCache<Name, UIImage>()
        cache.countLimit = 60
        return cache
    }()

    static func known(_ need: Need) -> UIImage? { known.object(forKey: Name(need)) }

    static func picture(of diagram: Diagram, _ need: Need) async -> UIImage {
        if let picture = known(need) { return picture }
        let picture = await diagram.picture(in: need.size, scale: need.scale, need.look)
        known.setObject(picture, forKey: Name(need))
        return picture
    }
}
