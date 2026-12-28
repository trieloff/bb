import Foundation
import Observation

/// All that was open in the last week, for the water. What was read stays on the device,
/// so that it's there from the start.
@MainActor
@Observable
final class ThreadWater {
    /// Nil for a server without it, and before it has read GitHub for the first time.
    private(set) var water: Water?
    /// The same for the Lock Screen, as of some time in the last quarter of an hour.
    private(set) var news: WaterNews?
    /// Another for each water, also from server to server.
    @ObservationIgnored private(set) var count = 0
    private static var counted = 0
    /// When that was.
    @ObservationIgnored private(set) var readAt = Date.distantPast

    @ObservationIgnored private var session: ServerSession?
    @ObservationIgnored private var file: URL?
    @ObservationIgnored private var key: String?
    @ObservationIgnored private var nextRead = ContinuousClock.now

    private static let interval: Duration = .seconds(30)
    /// How long a server without it isn't asked again.
    private static let pause: Duration = .seconds(300)

    private struct Kept: Codable {
        let key: String
        let work: Water.Work
    }

    func attach(_ session: ServerSession?) {
        self.session = session
        file = (session?.profile.id).map(Self.file)
        key = nil
        nextRead = .now
        let kept = file.flatMap { try? JSONDecoder().decode(Kept.self, from: Data(contentsOf: $0)) }
        key = kept?.key
        show(kept.map { Water($0.work) })
    }

    static func forget(_ profileID: String) {
        try? FileManager.default.removeItem(at: file(of: profileID))
    }

    nonisolated private static func file(of profileID: String) -> URL {
        let name = profileID.addingPercentEncoding(withAllowedCharacters: .alphanumerics)
        return .cachesDirectory.appending(path: "thread-water/\(name ?? "server").json")
    }

    private func show(_ water: Water?) {
        guard water != self.water else { return }
        Self.counted += 1
        count = Self.counted
        readAt = .now
        self.water = water
    }

    /// As of when to show it at that time, in steps: what's open goes on past now, so nobody
    /// sees a few minutes.
    func date(at time: Date) -> Date {
        let step = 15.0 * 60
        let start = (time.timeIntervalSinceReferenceDate / step).rounded(.down) * step
        return max(Date(timeIntervalSinceReferenceDate: start), readAt)
    }

    /// Works it out for the Lock Screen if there's another water or it got too old.
    private func renewNews() async {
        guard let water else { return news = nil }
        let date = date(at: .now)
        guard newsOf?.count != count || newsOf?.date != date else { return }
        let mark = (count: count, date: date)
        let next = await Self.news(of: water, at: date)
        guard mark.count == count else { return }
        newsOf = mark
        if next != news { news = next }
    }

    @ObservationIgnored private var newsOf: (count: Int, date: Date)?

    @concurrent
    nonisolated private static func news(of water: Water, at date: Date) async -> WaterNews? {
        WaterNews(water, at: date)
    }

    // MARK: - Reading

    private struct Known: Encodable { let known: String? }
    private struct Answer: Decodable {
        let key: String?
        let work: Water.Work?
    }

    /// For when something was done that changes whose it is.
    func readSoon() { nextRead = .now }

    /// Reads it again if it's time. The server says no more than that nothing changed when
    /// that's so.
    func read() async {
        guard let session, ContinuousClock.now >= nextRead else { return }
        nextRead = .now + Self.interval
        defer { Task { await renewNews() } }
        do {
            let data = try await ThreadBoard.send(
                ThreadBoard.rpc("listWork", Known(known: key)), session)
            guard let new = try await Self.decoded(data) else { return }
            guard session === self.session else { return }
            key = new.kept.key
            show(new.water)
            if let file { await Self.keep(new.kept, in: file) }
        } catch {
            guard session === self.session, !(error is CancellationError) else { return }
            let isMissing = (error as? ThreadBoard.RequestFailure)?.isMissing == true
            // One out of reach for a moment still has its water.
            guard isMissing || error is DecodingError else { return }
            nextRead = .now + Self.pause
            if isMissing {
                key = nil
                show(nil)
            }
        }
    }

    @concurrent
    nonisolated private static func decoded(_ data: Data) async throws -> (kept: Kept, water: Water)? {
        let answer = try PluginAnswer.result(Answer.self, data)
        guard let key = answer.key, let work = answer.work else { return nil }
        return (Kept(key: key, work: work), Water(work))
    }

    @concurrent
    nonisolated private static func keep(_ kept: Kept, in file: URL) async {
        guard let data = try? JSONEncoder().encode(kept) else { return }
        try? FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic)
    }
}
