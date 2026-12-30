import Foundation
import Observation
import UIKit

/// What the car needs of the app: the talk, what waits, and the answers. It asks the
/// server itself, as the app may have no window on the iPhone.
@MainActor
@Observable
final class CarDesk {
    let line: OpenLine
    let desk = AttentionDesk()
    let orb = CarOrb()
    private(set) var problem: CarPlan.Problem?
    @ObservationIgnored private let link: ServerLink?
    /// The designs and photos one can choose from, small enough for the car's screen.
    private(set) var pictures: [Picture: UIImage] = [:]
    /// What isn't a picture, so that nobody asks for it over and over.
    @ObservationIgnored private var useless: Set<Picture> = []
    @ObservationIgnored private var fetching: Task<Void, Never>?
    @ObservationIgnored private var reading: Task<Void, Never>?

    struct Picture: Hashable {
        enum Place: Hashable {
            case choice(AttentionChoice.ID)
            /// One of what the question is about.
            case question(Int)
        }

        let entry: Attention.Entry.ID
        /// The same question can come again, with other pictures.
        let posted: Date
        let place: Place

        init(_ place: Place, on entry: Attention.Entry) {
            (self.entry, posted, self.place) = (entry.id, entry.since, place)
        }
    }

    /// How often it looks for news while someone does.
    private static let pause = Duration.seconds(10)
    /// What waited last, for a car that comes back.
    private static var last: (server: ServerProfile, attention: Attention)?

    /// How long it waits for the server before it says so. It goes on waiting then.
    @ObservationIgnored private let patience: Duration

    init(
        link: ServerLink? = try? ServerLink.current(), line: OpenLine = OpenLine(on: .car),
        patience: Duration = .seconds(5)
    ) {
        self.link = link
        self.line = line
        self.patience = patience
        guard let link else {
            problem = .needsPhone
            return
        }
        desk.attach { request in
            try await link.send(request.method, request.path, request.body, type: request.bodyType)
        }
        line.onAnswer = { [weak self] in Task { await self?.refresh() } }
        // That nothing waited says little about now.
        if let last = Self.last, last.server == link.profile, !last.attention.entries.isEmpty {
            desk.receive(last.attention.meant(for: .car), asOf: .now)
        }
    }

    var stops: [Attention.Stop]? { desk.attention?.stops }

    var hasServer: Bool { link != nil }

    func follow(_ isFollowing: Bool) {
        reading?.cancel()
        reading = nil
        guard isFollowing else { return }
        reading = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refresh()
                try? await Task.sleep(for: Self.pause)
            }
        }
    }

    func tryAgain() {
        problem = nil
        follow(true)
    }

    func refresh() async {
        guard let link else { return }
        let began = ContinuousClock.now
        let late = Task { [weak self, patience] in
            try await Task.sleep(for: patience)
            if self?.problem == nil { self?.problem = .unreachable }
        }
        defer { late.cancel() }
        do {
            let attention = try await link.attention()
            late.cancel()
            // For the rows to have them from the start.
            await Thumbnails.follow(attention) { try await link.picture($0) }
            guard link === self.link else { return }
            problem = nil
            Self.last = (link.profile, attention)
            desk.receive(attention.meant(for: .car), asOf: began)
            fetchPictures()
        } catch is CancellationError {
        } catch let error as URLError where error.code == .cancelled {
        } catch {
            // What's there stays there through a tunnel.
            problem = CarPlan.Problem(error)
        }
    }

    /// Has the orb ready for a talk about a thread, or lets go of it.
    func mirror(_ threadID: String?) {
        let entry = threadID.flatMap { id in stops?.flatMap(\.entries).first { $0.threadID == id } }
        orb.mirror(entry.map { .init(threadID: $0.threadID, look: $0.look ?? $0.shown) }) { [link] hash in
            if let picture = Thumbnails.image(hash) { return picture }
            return (try? await link?.picture(hash)).flatMap(Thumbnails.square)
        }
    }

    /// Brings those that aren't here yet. One that didn't get through is tried again with
    /// the next news.
    private func fetchPictures() {
        guard fetching == nil, let link, let stops else { return }
        let entries = CarPlan.rows(stops, most: .max).map(\.entry)
        let sources = entries.flatMap(CarPlan.pictures)
        let wanted = Set(sources.map(\.picture))
        pictures = pictures.filter { wanted.contains($0.key) }
        useless.formIntersection(wanted)
        fetching = Task { [weak self] in
            for source in sources {
                guard let self, !Task.isCancelled else { return }
                let key = source.picture
                guard pictures[key] == nil, !useless.contains(key) else { continue }
                // Nothing moves here. A film has a still, if the server makes one.
                guard source.showing != .model else {
                    pictures[key] = CarSign.sign(of: .model)
                    continue
                }
                let data: Data
                do {
                    data = try await Self.data(source, from: link)
                } catch ServerLink.Failure.status(404) where source.showing == .film {
                    data = Data()
                } catch {
                    continue
                }
                if let picture = await PictureReader.image(in: data, fitting: 900) {
                    pictures[key] = picture
                } else if source.showing == .film {
                    pictures[key] = CarSign.sign(of: .film)
                } else {
                    useless.insert(key)
                }
            }
            self?.fetching = nil
        }
    }

    private static func data(_ source: CarPlan.PictureSource, from link: ServerLink) async throws -> Data {
        if let request = ThreadBoard.webRequest(for: source.address) {
            // Nobody makes a still of one that's elsewhere.
            guard source.showing == .picture else { return Data() }
            return try await URLSession.shared.data(for: request).0
        }
        let entry = source.entry
        let request = ThreadBoard.request(
            for: source.place, of: source.itemID, in: entry.threadID, posted: entry.since,
            isStill: source.showing == .film)
        return try await link.send(request.method, request.path, query: request.query, canRepeat: true)
    }

    func talk(about entry: Attention.Entry? = nil) async {
        let subject = entry.map { OpenLine.Subject(threadID: $0.threadID, entryID: $0.id) }
        if hasServer { await line.start(about: subject) }
    }

    /// Gives an answer by hand, and has the voice know.
    func give(_ answer: AttentionAnswer, to entry: Attention.Entry, saying receipt: String) async {
        if await desk.answer(answer, saying: receipt) {
            line.answered(entry.id, receipt, isUndone: false)
        }
        await refresh()
    }

    func undo() async {
        guard let last = desk.undoable else { return }
        await desk.undo()
        line.answered(last.entryID, last.text, isUndone: true)
        await refresh()
    }

    func close() {
        follow(false)
        line.hangUp()
        mirror(nil)
        // An answer that's still held goes out.
        Task { [desk] in await desk.release() }
    }
}
