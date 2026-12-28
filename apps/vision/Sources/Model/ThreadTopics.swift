import Foundation
import Observation

/// What a group of threads is about.
struct Topic: Codable, Hashable, Identifiable, Sendable {
    let id: String
    let name: String
    /// Open and settled ones.
    let threadIds: [String]
    /// The one with the most of them comes first.
    let projectIds: [String]
    /// How many of them worked on each of the last 14 days, the oldest first.
    let days: [Int]
}

/// What may be meant by the letters typed so far.
struct Suggestion: Decodable, Hashable, Identifiable, Sendable {
    let text: String
    /// How many have it.
    let threads: Int
    /// Set if it's a topic, whose threads can be listed.
    let topic: Topic?

    var id: Self { self }
}

/// The topics that rise this week, and what completes a search. The last topics stay on
/// the device, so that they're there from the start.
@MainActor
@Observable
final class ThreadTopics {
    typealias Send = @Sendable (ThreadBoard.Request) async throws -> Data

    /// The strongest first.
    private(set) var rising: [Topic] = []

    @ObservationIgnored private var send: Send?
    @ObservationIgnored private var file: URL?
    @ObservationIgnored private var nextRead = ContinuousClock.now
    /// Until when the server isn't asked for anything, as it has no topics.
    @ObservationIgnored private var silentUntil = ContinuousClock.now
    /// An answer of the server before doesn't count.
    @ObservationIgnored private var round = 0

    /// No more than this are shown at once.
    nonisolated static let most = 6
    /// The server looks for them once an hour.
    private static let interval: Duration = .seconds(900)
    /// How long a server without topics isn't asked for them.
    private static let pause: Duration = .seconds(3600)

    func attach(_ send: Send?, of profileID: String?) {
        round += 1
        self.send = send
        (nextRead, silentUntil) = (.now, .now)
        file = profileID.map(Self.file)
        rising =
            file.flatMap { try? Data(contentsOf: $0) }
            .flatMap { try? JSONDecoder().decode([Topic].self, from: $0) } ?? []
    }

    static func forget(_ profileID: String) {
        try? FileManager.default.removeItem(at: file(of: profileID))
    }

    nonisolated private static func file(of profileID: String) -> URL {
        let name = profileID.addingPercentEncoding(withAllowedCharacters: .alphanumerics)
        return .cachesDirectory.appending(path: "thread-topics/\(name ?? "server").json")
    }

    // MARK: - Asking

    private struct Limit: Encodable { let limit = ThreadTopics.most }
    private struct Letters: Encodable { let query: String }
    private struct Topics: Decodable { let topics: [Topic] }
    private struct Suggestions: Decodable { let suggestions: [Suggestion] }

    /// Reads the topics again if it's time.
    func read() async {
        guard ContinuousClock.now >= nextRead else { return }
        nextRead = .now + Self.interval
        guard let topics = await ask("listTopics", Limit(), Topics.self)?.topics else { return }
        take(topics)
    }

    /// None if anything goes wrong: the search does without.
    func suggestions(for text: String) async -> [Suggestion] {
        let letters = Letters(query: String(text.prefix(200)))
        return await ask("suggestSearch", letters, Suggestions.self)?.suggestions ?? []
    }

    private func ask<Answer: Decodable & Sendable>(
        _ method: String, _ input: some Encodable, _ type: Answer.Type
    ) async -> Answer? {
        guard let send, ContinuousClock.now >= silentUntil else { return nil }
        let round = round
        do {
            let answer = try await Self.decoded(type, try await send(ThreadBoard.rpc(method, input)))
            return round == self.round ? answer : nil
        } catch {
            guard round == self.round, (error as? ThreadBoard.RequestFailure)?.isMissing == true
            else { return nil }
            silentUntil = .now + Self.pause
            nextRead = silentUntil
            take([])
            return nil
        }
    }

    @concurrent
    nonisolated private static func decoded<Answer: Decodable & Sendable>(
        _ type: Answer.Type, _ data: Data
    ) async throws -> Answer { try PluginAnswer.result(type, data) }

    private func take(_ topics: [Topic]) {
        guard topics != rising else { return }
        rising = topics
        guard let file else { return }
        guard !topics.isEmpty else {
            try? FileManager.default.removeItem(at: file)
            return
        }
        try? FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        // Their names may be private.
        try? JSONEncoder().encode(topics).write(to: file, options: [.atomic, .completeFileProtection])
    }
}
