import SwiftUI

/// What a browser an agent uses without a window shows, as the plugin browser-automation tells it.
@MainActor
@Observable
final class BrowserFeed {
    typealias Send = @Sendable (ThreadBoard.Request) async throws -> Data

    enum Phase: Equatable {
        case connecting, live, ended
        /// Out of reach, or another thread's. Whoever looks again asks again.
        case unavailable
    }

    /// How large its pictures are to be.
    enum Size: String, Encodable, Sendable { case thumbnail, full }

    struct Frame: Sendable {
        let sequence: Int
        let picture: UIImage
        let title, url: String

        /// What to call the page; nil if it has no name of its own.
        var name: String? {
            let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
            return name.isEmpty || name == url ? nil : name
        }

        var host: String? { URL(string: url)?.host() }

        /// The page it's of, wherever on that.
        var page: String { url.prefix { $0 != "#" }.description }
    }

    struct Place: Hashable, Sendable {
        let server, threadID, session: String
    }

    /// How long to wait between two questions, and after the first that failed.
    struct Pace {
        var next = Duration.milliseconds(400)
        var failure = Duration.seconds(2)
        /// How many may fail in a row.
        var patience = 5
    }

    private(set) var phase = Phase.connecting
    /// The last one stays when the browser is gone.
    private(set) var frame: Frame?
    /// The pages the agent was on before this one, the latest first. Each is there once.
    private(set) var earlier: [Frame] = []
    /// How wide the first one was for its height. The card keeps that, so that nothing below it moves.
    private(set) var shape: Double?
    let place: Place
    /// How many pages it keeps.
    private let memory: Int

    /// As many as there's room for behind one.
    nonisolated static let mostEarlier = 3

    #if os(visionOS)
        init(_ place: Place, memory: Int = mostEarlier) { (self.place, self.memory) = (place, memory) }
    #else
        init(_ place: Place, memory: Int = 0) { (self.place, self.memory) = (place, memory) }
    #endif

    /// Asks for what's new until the caller stops or the browser is gone.
    func follow(_ size: Size, pace: Pace = Pace(), _ send: Send) async {
        guard phase != .ended else { return }
        var failures = 0
        while !Task.isCancelled {
            do {
                let answer = try await Self.ask(place, after: frame?.sequence ?? 0, size, send)
                guard !Task.isCancelled else { return }
                failures = 0
                guard answer.isLive else {
                    phase = .ended
                    return
                }
                if let frame = answer.frame {
                    await keep(before: frame)
                    guard !Task.isCancelled else { return }
                    self.frame = frame
                    if shape == nil { shape = frame.picture.size.width / max(1, frame.picture.size.height) }
                }
                if frame != nil { phase = .live }
                try? await Task.sleep(for: pace.next)
            } catch {
                guard !Task.isCancelled else { return }
                failures += 1
                let isMissing = (error as? ThreadBoard.RequestFailure)?.isMissing == true
                if isMissing || failures >= pace.patience {
                    phase = .unavailable
                    return
                }
                try? await Task.sleep(for: pace.failure * (1 << (failures - 1)))
            }
        }
    }

    /// Keeps the page that's gone with this one.
    private func keep(before next: Frame) async {
        guard memory > 0, let last = frame, last.page != next.page else { return }
        var pages = earlier
        // It's further back then, and small will do.
        let size = last.picture.size
        let scale = min(1, 640 / max(size.width, size.height, 1))
        let picture =
            scale < 1
            ? await last.picture.byPreparingThumbnail(ofSize: CGSize(width: size.width * scale, height: size.height * scale))
            : nil
        pages.insert(
            Frame(sequence: last.sequence, picture: picture ?? last.picture, title: last.title, url: last.url), at: 0)
        var known: Set = [next.page]
        earlier = Array(pages.filter { known.insert($0.page).inserted }.prefix(memory))
    }

    // MARK: - The plugin

    private struct Input: Encodable {
        let threadId, sessionId: String
        let afterSequence: Int
        let size: Size
    }

    private struct Output: Decodable {
        struct Session: Decodable { let state, backend: String }
        struct Frame: Decodable {
            let sequence: Int
            let data: Data
            let title, url: String
        }
        let session: Session
        let frame: Frame?
    }

    /// The plugin answers once there's something new, or after five seconds without it.
    @concurrent
    private static func ask(
        _ place: Place, after sequence: Int, _ size: Size, _ send: Send
    ) async throws -> (isLive: Bool, frame: Frame?) {
        let input = Input(
            threadId: place.threadID, sessionId: place.session, afterSequence: sequence, size: size)
        let data = try await send(
            .init(
                method: "POST", path: "plugins/browser-automation/rpc/preview",
                body: try JSONEncoder().encode(input)))
        let output = try PluginAnswer.result(Output.self, data)
        guard output.session.state == "ready", output.session.backend == "local" else { return (false, nil) }
        guard let frame = output.frame else { return (true, nil) }
        guard let picture = UIImage(data: frame.data) else { throw CocoaError(.coderInvalidValue) }
        return (
            true,
            Frame(
                sequence: frame.sequence, picture: await picture.byPreparingForDisplay() ?? picture,
                title: frame.title, url: frame.url)
        )
    }
}

/// The browsers seen last, so that one keeps its picture when the person comes back to it.
@MainActor
enum BrowserFeeds {
    private static var feeds: [BrowserFeed] = []
    private static let most = 12

    static func feed(_ place: BrowserFeed.Place) -> BrowserFeed {
        let index = feeds.firstIndex { $0.place == place }
        let feed = index.map { feeds.remove(at: $0) } ?? BrowserFeed(place)
        feeds.append(feed)
        if feeds.count > most { feeds.removeFirst() }
        return feed
    }
}
