import Foundation
import FoundationModels
import Observation

/// Says in one sentence what an agent wrote while the person was away. The
/// model runs on the device, and only where there is one; nothing leaves it.
@MainActor
@Observable
final class NewsWriter {
    struct Place: Hashable, Sendable {
        let threadID: String
        let since: Date
    }

    static let shared = NewsWriter()

    private(set) var lines: [Place: String] = [:]
    /// Those that were tried, so that none is written twice.
    @ObservationIgnored private var tried: Set<Place> = []
    @ObservationIgnored private let model: @Sendable (_ text: String) async throws -> String?

    init(model: @escaping @Sendable (_ text: String) async throws -> String? = NewsWriter.onDevice) {
        self.model = model
    }

    func write(_ place: Place, from answers: [String]) async {
        guard let text = Self.material(answers), tried.insert(place).inserted else { return }
        guard let line = try? await model(text) else { return }
        let sentence = line.trimmingCharacters(in: .whitespacesAndNewlines)
        // One that went on and on isn't short news.
        if !sentence.isEmpty, sentence.count <= Self.longest { lines[place] = sentence }
    }

    private static let longest = 280
    /// The model takes only so much, and the end is the newest.
    private static let mostMaterial = 6000
    /// Anything shorter is read as fast as a sentence about it.
    private static let leastMaterial = 400

    static func material(_ answers: [String]) -> String? {
        let text = answers.joined(separator: "\n\n")
        return text.count < leastMaterial ? nil : String(text.suffix(mostMaterial))
    }

    nonisolated static func onDevice(_ text: String) async throws -> String? {
        guard case .available = SystemLanguageModel.default.availability else { return nil }
        let session = LanguageModelSession(
            instructions: """
                You tell a person what an agent did while they were away. Answer with one plain \
                sentence of at most 25 words, in the language of the text. Say only what the text \
                says. Start with what matters most to the person, such as a question to them. No \
                Markdown, no introduction.
                """)
        return try await session.respond(
            to: "What the agent wrote:\n\n\(text)", options: .init(temperature: 0.2)
        ).content
    }
}
