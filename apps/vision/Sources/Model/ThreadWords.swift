import Foundation

/// The words that several threads use, which the message box keeps as they are. The last
/// ones stay on the device, so that they're there from the start.
@MainActor
final class ThreadWords {
    private(set) var known = KnownWords([])

    private var send: ThreadTopics.Send?
    private var file: URL?
    private var nextRead = ContinuousClock.now
    /// An answer of the server before doesn't count.
    private var round = 0

    /// The server looks for them once an hour, and may not have any.
    private static let interval: Duration = .seconds(3600)
    /// How long after no answer it's asked again.
    private static let pause: Duration = .seconds(300)

    func attach(_ send: ThreadTopics.Send?, of profileID: String?) {
        round += 1
        self.send = send
        nextRead = .now
        file = profileID.map(Self.file)
        known = KnownWords(
            file.flatMap { try? Data(contentsOf: $0) }
                .flatMap { try? JSONDecoder().decode([String].self, from: $0) } ?? [])
    }

    static func forget(_ profileID: String) {
        try? FileManager.default.removeItem(at: file(of: profileID))
    }

    private static func file(of profileID: String) -> URL {
        let name = profileID.addingPercentEncoding(withAllowedCharacters: .alphanumerics)
        return .cachesDirectory.appending(path: "thread-words/\(name ?? "server").json")
    }

    private struct Nothing: Encodable {}
    private struct Answer: Decodable {
        let words: [String]
        /// Nil before the server has looked for them.
        let foundAt: Double?
    }

    /// Reads them again if it's time.
    func read() async {
        guard let send, ContinuousClock.now >= nextRead else { return }
        nextRead = .now + Self.interval
        let round = round
        do {
            let (words, known) = try await Self.decoded(
                try await send(ThreadBoard.rpc("listWords", Nothing())))
            guard round == self.round else { return }
            guard let words else {
                nextRead = .now + Self.pause
                return
            }
            self.known = known
            keep(words)
        } catch {
            guard round == self.round else { return }
            // An older server has none. Those of before do no harm.
            let isMissing = (error as? ThreadBoard.RequestFailure)?.isMissing == true
            if !isMissing { nextRead = .now + Self.pause }
        }
    }

    @concurrent
    nonisolated private static func decoded(_ data: Data) async throws -> ([String]?, KnownWords) {
        let answer = try PluginAnswer.result(Answer.self, data)
        return (answer.foundAt == nil ? nil : answer.words, KnownWords(answer.words))
    }

    private func keep(_ words: [String]) {
        guard let file else { return }
        try? FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        // They may be private.
        try? JSONEncoder().encode(words).write(to: file, options: [.atomic, .completeFileProtection])
    }
}
