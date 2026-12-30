import Observation
import SwiftUI

/// A small picture for each project that has one: its own, or its owner's icon, as the
/// Decisions plugin finds them. They stay on the device, ready for the lists.
@MainActor
@Observable
final class ProjectPictures {
    /// Cut to what a list shows of it.
    struct Look: Sendable {
        let tile: UIImage
        /// For a menu, which draws an image as it is.
        let sign: UIImage
    }

    private struct Entry: Codable, Equatable, Sendable {
        let projectId: String
        /// Of what's in the picture. Projects may share one.
        let hash: String
        /// "icon" if it's the owner's. Nil in what an earlier version kept.
        let kind: String?
    }

    /// By the project's id.
    private(set) var looks: [String: Look] = [:]

    @ObservationIgnored private var made: [String: Look] = [:]
    /// What's in the picture of each project that has it in common with others.
    @ObservationIgnored private var shared: [String: String] = [:]
    @ObservationIgnored private var tinted: [Tint: Look] = [:]
    @ObservationIgnored private var session: ServerSession?
    @ObservationIgnored private var folder: URL?
    @ObservationIgnored private var nextRead = ContinuousClock.now
    @ObservationIgnored private var restoring: Task<Void, Never>?

    private static let interval: Duration = .seconds(900)
    /// How long a server without these pictures isn't asked for them.
    private static let pause: Duration = .seconds(3600)
    /// How many are loaded at once, and shown at once.
    private static let batch = 6
    nonisolated private static let list = "projects.json"

    func attach(_ session: ServerSession?) {
        self.session = session
        restoring?.cancel()
        looks = [:]
        made = [:]
        shared = [:]
        tinted = [:]
        nextRead = .now
        folder = (session?.profile.id).map(Self.folder)
        guard let folder, let session else { return }
        restoring = Task {
            let entries = await Self.entries(in: folder)
            await show(entries, from: folder, session, isKept: true)
        }
    }

    private struct Tint: Hashable {
        let hash: String
        let hue: Int
    }

    /// An icon that several projects share tells none of them from the others, so each has
    /// it in its own colour.
    func look(of projectID: String, hue: Int) -> Look? {
        guard let look = looks[projectID], let hash = shared[projectID] else { return looks[projectID] }
        let tint = Tint(hash: hash, hue: hue)
        if let known = tinted[tint] { return known }
        let own = Self.tinted(look, hue)
        tinted[tint] = own
        return own
    }

    static func forget(_ profileID: String) {
        try? FileManager.default.removeItem(at: folder(of: profileID))
    }

    nonisolated private static func folder(of profileID: String) -> URL {
        let name = profileID.addingPercentEncoding(withAllowedCharacters: .alphanumerics)
        return .cachesDirectory.appending(path: "project-pictures/\(name ?? "server")")
    }

    // MARK: - Reading

    /// Reads them again if it's time.
    func readAll() async {
        struct Everything: Encodable {}
        guard let session, let folder, ContinuousClock.now >= nextRead else { return }
        nextRead = .now + Self.interval
        do {
            let data = try await ThreadBoard.send(
                ThreadBoard.rpc("listProjectPictures", Everything()), session)
            let entries = try await Self.decoded(data)
            await restoring?.value
            guard session === self.session else { return }
            await show(entries, from: folder, session, isKept: false)
            guard session === self.session else { return }
            await Self.keep(entries, in: folder)
        } catch {
            guard session === self.session, (error as? ThreadBoard.RequestFailure)?.isMissing == true
            else { return }
            nextRead = .now + Self.pause
        }
    }

    /// Puts in place what's there, and then what has to be loaded, a few at a time.
    private func show(
        _ entries: [Entry], from folder: URL, _ session: ServerSession, isKept: Bool
    ) async {
        var missing = Array(Set(entries.map(\.hash)).subtracting(made.keys)).sorted()
        if !isKept { place(entries) }
        while !missing.isEmpty {
            // All that's on the device comes at once.
            let next = isKept ? missing[...] : missing.prefix(Self.batch)
            missing.removeFirst(next.count)
            let new = await Self.looks(next, in: folder, isKept ? nil : session)
            guard session === self.session, !Task.isCancelled else { return }
            made.merge(new) { _, new in new }
            if !new.isEmpty { place(entries) }
        }
    }

    private func place(_ entries: [Entry]) {
        let icons = Dictionary(grouping: entries.filter { $0.kind == "icon" }, by: \.hash)
        shared = icons.filter { $0.value.count > 1 && made[$0.key] != nil }.values.joined()
            .reduce(into: [:]) { $0[$1.projectId] = $1.hash }
        let next = entries.reduce(into: [:]) { looks, entry in
            // Until its next one is loaded, a project keeps the one it has.
            looks[entry.projectId] = made[entry.hash] ?? self.looks[entry.projectId]
        }
        // Lists are drawn anew for each of these.
        let isSame = next.count == looks.count && next.allSatisfy { looks[$0.key]?.tile === $0.value.tile }
        if !isSame { looks = next }
    }

    private struct Answer: Decodable { let projects: [Entry] }

    @concurrent
    nonisolated private static func decoded(_ data: Data) async throws -> [Entry] {
        try PluginAnswer.result(Answer.self, data).projects
    }

    @concurrent
    nonisolated private static func entries(in folder: URL) async -> [Entry] {
        let data = try? Data(contentsOf: folder.appending(path: list))
        return data.flatMap { try? JSONDecoder().decode([Entry].self, from: $0) } ?? []
    }

    /// Lets go of the pictures no project has any more.
    @concurrent
    nonisolated private static func keep(_ entries: [Entry], in folder: URL) async {
        guard let data = try? JSONEncoder().encode(entries) else { return }
        let files = FileManager.default
        try? files.createDirectory(at: folder, withIntermediateDirectories: true)
        try? data.write(to: folder.appending(path: list), options: .atomic)
        let known = Set(entries.map { ThreadCovers.file(of: $0.hash, in: folder).lastPathComponent })
        for name in (try? files.contentsOfDirectory(atPath: folder.path(percentEncoded: false))) ?? []
        where name.hasSuffix(".jpg") && !known.contains(name) {
            try? files.removeItem(at: folder.appending(path: name))
        }
    }

    // MARK: - Pictures

    /// Without a session only those on the device.
    @concurrent
    nonisolated private static func looks(
        _ hashes: ArraySlice<String>, in folder: URL, _ session: ServerSession?
    ) async -> [String: Look] {
        await withTaskGroup(of: (String, Look?).self) { group in
            for hash in hashes {
                group.addTask {
                    let data =
                        if let session {
                            await ThreadCovers.data(of: hash, in: folder, session)
                        } else {
                            try? Data(contentsOf: ThreadCovers.file(of: hash, in: folder))
                        }
                    return (hash, data.flatMap(look))
                }
            }
            return await group.reduce(into: [:]) { $0[$1.0] = $1.1 }
        }
    }

    /// The middle of a picture, as large as a row's place for it on any screen.
    nonisolated static func look(_ data: Data) -> Look? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
            let picture = CGImageSourceCreateImageAtIndex(source, 0, nil)
        else { return nil }
        return Look(
            tile: square(picture, side: 48, scale: 3), sign: square(picture, side: 24, scale: 3, radius: 5.5))
    }

    /// The middle of a picture alone.
    nonisolated static func square(_ data: Data, side: Double, scale: Double) -> UIImage? {
        // The short side has to be that long.
        CGImageSourceCreateWithData(data as CFData, nil)
            .flatMap {
                CGImageSourceCreateThumbnailAtIndex(
                    $0, 0,
                    [
                        kCGImageSourceCreateThumbnailFromImageAlways: true,
                        kCGImageSourceCreateThumbnailWithTransform: true,
                        kCGImageSourceThumbnailMaxPixelSize: side * scale * 3,
                    ] as CFDictionary)
            }
            .map { square($0, side: side, scale: scale) }
    }

    nonisolated private static func square(
        _ picture: CGImage, side: Double, scale: Double, radius: Double = 0
    ) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = radius == 0
        format.preferredRange = .standard
        let place = CGRect(x: 0, y: 0, width: side, height: side)
        let share = side / Double(min(picture.width, picture.height))
        let size = CGSize(width: Double(picture.width) * share, height: Double(picture.height) * share)
        return UIGraphicsImageRenderer(bounds: place, format: format).image { context in
            if radius > 0 { UIBezierPath(roundedRect: place, cornerRadius: radius).addClip() }
            context.cgContext.interpolationQuality = .high
            UIImage(cgImage: picture).draw(
                in: CGRect(
                    x: (side - size.width) / 2, y: (side - size.height) / 2, width: size.width,
                    height: size.height))
        }.withRenderingMode(.alwaysOriginal)
    }

    /// The same from dark to light in one colour.
    private static func tinted(_ look: Look, _ hue: Int) -> Look {
        let dark = parts(Color(lightness: 0.32, chroma: 0.09, hue: Double(hue)))
        let light = parts(Color(lightness: 0.95, chroma: 0.05, hue: Double(hue)))
        let between = zip(light, dark).map { max(0, $0 - $1) }
        let format = UIGraphicsImageRendererFormat()
        format.scale = look.tile.scale
        format.opaque = true
        format.preferredRange = .standard
        let place = CGRect(origin: .zero, size: look.tile.size)
        let tile = UIGraphicsImageRenderer(bounds: place, format: format).image { _ in
            look.tile.draw(in: place)
            UIColor.gray.setFill()
            UIRectFillUsingBlendMode(place, .color)
            UIColor(red: between[0], green: between[1], blue: between[2], alpha: 1).setFill()
            UIRectFillUsingBlendMode(place, .multiply)
            UIColor(red: dark[0], green: dark[1], blue: dark[2], alpha: 1).setFill()
            UIRectFillUsingBlendMode(place, .plusLighter)
        }.withRenderingMode(.alwaysOriginal)
        guard let picture = tile.cgImage else { return look }
        return Look(tile: tile, sign: square(picture, side: 24, scale: 3, radius: 5.5))
    }

    private static func parts(_ colour: Color) -> [Double] {
        var (red, green, blue) = (CGFloat(0), CGFloat(0), CGFloat(0))
        UIColor(colour).getRed(&red, green: &green, blue: &blue, alpha: nil)
        return [red, green, blue].map { min(1, max(0, $0)) }
    }
}
