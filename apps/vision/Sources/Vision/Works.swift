import Observation
import UIKit

/// Something a thread made that can be picked up.
struct Work: Identifiable, Equatable {
    enum Kind: Equatable {
        /// One of the designs a question lets the person choose from.
        case design(Attention.Entry, Int)
        case pull(PullRequest)
        /// Where the picture is.
        case picture(String)
        case page(AgentPage)
    }

    let threadID, projectID: String
    let kind: Kind

    var id: String {
        switch kind {
        case .design(let entry, let index): "\(entry.id)#\(index)"
        case .pull(let pull): "\(threadID) \(pull.url.absoluteString)"
        // Some have all of the picture in their address.
        case .picture(let source): "\(threadID) picture \(source.hashValue)"
        case .page(let page): "\(threadID) page \(page.hashValue)"
        }
    }

    var title: String {
        switch kind {
        case .design(let entry, let index): entry.options[index].title
        case .pull(let pull): "#\(pull.number)"
        case .picture: "Picture"
        case .page(let page): page.name
        }
    }
}

/// What the threads of the open coordinator made lately, read as they're looked at.
@MainActor
@Observable
final class Works {
    /// The latest first, by thread. Nil for one that wasn't read yet.
    private(set) var found: [String: [Work]] = [:]
    private(set) var images: [Work.ID: UIImage] = [:]
    /// As of which news of a thread it was read.
    @ObservationIgnored private var dates: [String: Date] = [:]
    @ObservationIgnored private var engine: TimelineEngine?
    @ObservationIgnored private weak var session: ServerSession?

    /// How many turns of a thread to go through, and how many of its pictures to show.
    private static let turns = 12
    private static let mostPictures = 3
    /// Sharp enough in hand.
    private static let side = 1100.0

    /// Lets go of what other coordinators' threads made.
    func forget(allBut threadIDs: Set<String>) {
        guard !Set(found.keys).isSubset(of: threadIDs) else { return }
        let gone = found.filter { !threadIDs.contains($0.key) }
        for work in gone.values.joined() { images[work.id] = nil }
        found = found.filter { threadIDs.contains($0.key) }
        dates = dates.filter { threadIDs.contains($0.key) }
    }

    func read(_ threads: [ThreadSummary], on board: ThreadBoard) async {
        guard let session = board.session else { return }
        if session !== self.session {
            self.session = session
            found = [:]
            images = [:]
            dates = [:]
        }
        for thread in threads where dates[thread.id] != thread.attentionAt {
            guard let works = await works(of: thread, board, session) else { continue }
            guard !Task.isCancelled, session === board.session else { return }
            found[thread.id] = works
            var isWhole = true
            for work in works where images[work.id] == nil {
                guard case .picture(let source) = work.kind else { continue }
                let data = try? await ThreadBoard.content(
                    of: source, threadID: thread.id, projectID: thread.projectID, session)
                let image =
                    if let data { await PictureReader.image(in: data, fitting: Self.side) } else {
                        UIImage?.none
                    }
                guard !Task.isCancelled else { return }
                if let image {
                    images[work.id] = image
                } else if data == nil {
                    isWhole = false
                }
                // One whose file is gone has nothing to show.
                if image == nil { found[thread.id]?.removeAll { $0.id == work.id } }
            }
            // What couldn't be had is asked for again later.
            if isWhole { dates[thread.id] = thread.attentionAt }
        }
    }

    /// The designs a question is about, once the desk has their files.
    func readDesigns(of entry: Attention.Entry, on board: ThreadBoard) async {
        for index in entry.options.indices {
            let work = Work(
                threadID: entry.threadID, projectID: entry.projectID, kind: .design(entry, index))
            guard images[work.id] == nil, case .there(let look) = board.designs[entry, index],
                let image = await PictureReader.image(in: look.file, fitting: Self.side)
            else { continue }
            images[work.id] = image
        }
    }

    /// Nil if the server didn't say.
    private func works(
        of thread: ThreadSummary, _ board: ThreadBoard, _ session: ServerSession
    ) async -> [Work]? {
        let call = ThreadBoard.Request(
            method: "GET", path: "threads/\(thread.id)/timeline",
            query: [
                URLQueryItem(name: "segmentLimit", value: "\(Self.turns)"),
                URLQueryItem(name: "deferContent", value: "true"),
            ])
        async let answer = board.latestAnswer(in: thread.id)
        guard let data = try? await ThreadBoard.send(call, session), let engine = try? engineOrNew(),
            let sources = try? await engine.pictures(String(decoding: data, as: UTF8.self))
        else { return nil }
        let pages = await answer?.pages ?? []
        func work(_ kind: Work.Kind) -> Work {
            Work(threadID: thread.id, projectID: thread.projectID, kind: kind)
        }
        var seen: Set<Work.ID> = []
        return (pages.map { work(.page($0)) }
            + sources.prefix(Self.mostPictures).map { work(.picture($0)) })
            .filter { seen.insert($0.id).inserted }
    }

    private func engineOrNew() throws -> TimelineEngine {
        let engine = try engine ?? TimelineEngine()
        self.engine = engine
        return engine
    }
}

extension MessageText {
    /// The pages in it, wherever they are.
    var pages: [AgentPage] { Self.pages(in: blocks) }

    private static func pages(in blocks: [Block]) -> [AgentPage] {
        blocks.flatMap { block -> [AgentPage] in
            switch block {
            case .page(let page): [page]
            case .quote(let blocks): pages(in: blocks)
            case .list(let items): items.flatMap { pages(in: $0.blocks) }
            default: []
            }
        }
    }
}
