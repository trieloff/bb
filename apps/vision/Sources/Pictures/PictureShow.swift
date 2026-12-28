import SwiftUI

/// Pictures to look at one after the other, as large as the window.
@MainActor
@Observable
final class PictureShow {
    struct Slide: Equatable, Identifiable, Sendable {
        /// The same picture may be in several places. Each has a small copy of its own, which
        /// this one grows out of.
        struct ID: Hashable, Sendable {
            let place, source: String
        }

        let id: ID
        /// What it says of itself, or else what its file is called.
        let title: String

        /// The same to listen to: "home light" for "home-light.png".
        var spoken: String {
            let words = title.replacing(/\.\w{2,5}$/, with: "")
            guard words != title else { return title.isEmpty ? "Picture" : title }
            return words.replacing(/[-_]+/, with: " ")
        }

        init(place: String, source: String, label: String = "") {
            id = ID(place: place, source: source)
            let name = source.hasPrefix("data:") ? "" : (source as NSString).lastPathComponent
            title = label.isEmpty ? String(name.prefix { $0 != "?" && $0 != "#" }) : label
        }
    }

    typealias Fetch = @MainActor (String) async -> PictureFates.Fate

    private(set) var slides: [Slide] = []
    var current: Slide.ID?
    var isOpen = false
    /// Those that are ready: the one in front and those next to it.
    private(set) var looks: [Slide.ID: UIImage] = [:]
    private(set) var files: [Slide.ID: URL] = [:]
    /// Those that can't be had for now.
    private(set) var missing: Set<Slide.ID> = []
    @ObservationIgnored private var fetch: Fetch = { _ in .gone }
    @ObservationIgnored private var sharp: Slide.ID?

    /// Wide enough for any screen.
    private static let side = 2400.0
    /// Enough to go close to, and not too much to hold.
    private static let sharpSide = 6000.0

    /// - Parameter look: the small copy, to begin with.
    func open(_ id: Slide.ID, among slides: [Slide], look: UIImage? = nil, fetch: @escaping Fetch) {
        (self.slides, self.fetch) = (slides, fetch)
        (files, missing, sharp) = ([:], [], nil)
        looks = look.map { [id: $0] } ?? [:]
        current = id
        isOpen = true
    }

    func close() { isOpen = false }

    /// How many there are behind the one in front.
    var left: Int {
        slides.firstIndex { $0.id == current }.map { slides.count - 1 - $0 } ?? 0
    }

    /// Puts more behind those there are.
    func add(_ more: Slide) {
        if isOpen, !slides.contains(where: { $0.id == more.id }) { slides.append(more) }
    }

    var slide: Slide? { slides.first { $0.id == current } }

    /// As "3 of 12".
    var count: String? {
        guard slides.count > 1, let place = slides.firstIndex(where: { $0.id == current }) else { return nil }
        return "\(place + 1) of \(slides.count)"
    }

    func canGo(_ step: Int) -> Bool { neighbour(step) != nil }

    func go(_ step: Int) {
        if let next = neighbour(step) { current = next.id }
    }

    private func neighbour(_ step: Int) -> Slide? {
        guard let place = slides.firstIndex(where: { $0.id == current }) else { return nil }
        return slides.indices.contains(place + step) ? slides[place + step] : nil
    }

    // MARK: - Getting them

    /// Has the one in front and those next to it ready, and leaves out what's gone.
    func prepare() async {
        guard let current else { return }
        if sharp != current { sharp = nil }
        await load(current)
        for step in [1, -1] {
            while !Task.isCancelled, let next = neighbour(step), await !load(next.id) {
                slides.removeAll { $0.id == next.id }
            }
        }
        guard !Task.isCancelled else { return }
        let near = Set([current] + [1, -1].compactMap { neighbour($0)?.id })
        looks = looks.filter { near.contains($0.key) }
    }

    /// Answers whether there is such a picture.
    @discardableResult
    private func load(_ id: Slide.ID) async -> Bool {
        // One that was looked at closely is more than its neighbour needs.
        let isReady = looks[id].map { id == current || $0.longest <= Self.side } ?? false
        if files[id] != nil, isReady { return true }
        switch await fetch(id.source) {
        case .there(let file, _):
            files[id] = file
            let look = await PictureReader.image(in: file, fitting: Self.side)
            if let look, sharp != id { looks[id] = look }
            if look == nil, looks[id] == nil { missing.insert(id) } else { missing.remove(id) }
            return true
        case .unreachable:
            missing.insert(id)
            return true
        case .gone:
            missing.insert(id)
            return false
        }
    }

    /// Gets all there is to see of the one in front, for someone who goes closer.
    func sharpen() async {
        guard let id = current, sharp != id, let file = files[id], let look = looks[id],
            look.longest >= Self.side - 1
        else { return }
        sharp = id
        if let image = await PictureReader.image(in: file, fitting: Self.sharpSide), current == id {
            looks[id] = image
        }
    }
}

extension UIImage {
    fileprivate var longest: Double { max(size.width, size.height) }
}

// MARK: - Files that are here

extension PictureShow {
    func open(_ file: URL, among files: [URL]) {
        let slides = files.map { Slide(place: "", source: $0.path(percentEncoded: false)) }
        open(.init(place: "", source: file.path(percentEncoded: false)), among: slides) {
            .there(URL(filePath: $0), shape: 1)
        }
    }
}

// MARK: - All there are in a thread

extension Conversation {
    /// Opens one with all others of the thread next to it, each once: where it's `own`, among
    /// those it was with, or else where it first came.
    func open(
        _ id: PictureShow.Slide.ID, among own: [PictureShow.Slide], look: UIImage? = nil,
        in show: PictureShow
    ) {
        // Those that are known to be gone aren't worth a stop.
        let slides = PictureShow.Slide.all(entries.map(\.row), own: own)
            .filter { $0.id == id || pictures[$0.id.source] != .gone }
        show.open(id, among: slides, look: look) { [weak self] in await self?.fate(of: $0) ?? .gone }
    }

    /// Opens one that a message leads to. Answers whether there is such a message.
    func open(link path: String, in show: PictureShow) -> Bool {
        let row = entries.last { $0.row.pictures.contains { $0.source == path } }?.row
        guard let row else { return false }
        let own = row.slides
        guard let slide = own.first(where: { $0.id.source == path }) else { return false }
        open(slide.id, among: own, in: show)
        return true
    }
}

extension PictureShow.Slide {
    static func all(_ rows: [TimelineRow], own: [Self]) -> [Self] {
        guard let place = own.first?.id.place, rows.contains(where: { $0.id == place }) else { return own }
        var known = Set(own.map(\.id.source))
        return rows.flatMap { row in
            row.id == place ? own : row.slides.filter { known.insert($0.id.source).inserted }
        }
    }
}

extension TimelineRow {
    /// The pictures one sees in it, and those it leads to.
    var pictures: [MessageText.Picture] {
        func attached(_ sources: [String]) -> [MessageText.Picture] { sources.map { .init(source: $0, alt: "") } }
        return switch self {
        case .message(let row): attached(row.attachments.images) + row.text.pictures
        case .answer(let row): row.text.pictures + attached(row.attachments.images)
        case .run(let row): attached(row.pictures.map(\.path))
        case .notice, .mail, .fault, .activity, .divider: []
        }
    }

    var slides: [PictureShow.Slide] {
        var known: Set<String> = []
        return pictures.filter { known.insert($0.source).inserted }
            .map { .init(place: id, source: $0.source, label: $0.alt) }
    }
}

extension MessageText {
    /// Those in it and the files it leads to, in their order.
    var pictures: [Picture] { blocks.flatMap(\.shown) }
}

extension MessageText.Block {
    fileprivate var shown: [MessageText.Picture] {
        switch self {
        case .pictures(let pictures): pictures
        case .paragraph(let text), .heading(_, let text): Self.linked(in: text)
        case .quote(let blocks): blocks.flatMap(\.shown)
        case .list(let items): items.flatMap { $0.blocks.flatMap(\.shown) }
        case .table(let table): table.rows.joined().flatMap(Self.linked)
        case .code, .page, .unfinishedPage, .surface, .unfinishedSurface, .rule: []
        }
    }

    private static func linked(in text: AttributedString) -> [MessageText.Picture] {
        text.runs.compactMap { run in
            guard let url = run.link, let path = FileLink(url.relativeString)?.picture else { return nil }
            return .init(source: path, alt: String(text[run.range].characters))
        }
    }
}

extension FileLink {
    /// Its path if a picture is there that needs no folder to be found.
    var picture: String? {
        guard lines == nil, path.hasPrefix("/") else { return nil }
        return SideFile(place: .storage(environmentID: nil, threadID: nil), path: path).kind == .picture ? path : nil
    }
}
