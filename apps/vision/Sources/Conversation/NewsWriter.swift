import Foundation
import FoundationModels
import Observation

/// Finds the one sentence that tells most of what an agent wrote while the
/// person was away. The model runs on the device, and only where there is one;
/// nothing leaves it. It only chooses: a small model's own sentences get things
/// wrong, such as that something failed.
@MainActor
@Observable
final class NewsWriter {
    typealias Choose = @Sendable (_ sentences: [String]) async throws -> Int?

    struct Place: Hashable, Sendable {
        let threadID: String
        let since: Date
    }

    static let shared = NewsWriter()

    private(set) var lines: [Place: String] = [:]
    /// Those that were tried, so that none is asked for twice.
    @ObservationIgnored private var tried: Set<Place> = []
    @ObservationIgnored private let choose: Choose

    init(choose: @escaping Choose = NewsWriter.onDevice) {
        self.choose = choose
    }

    func write(_ place: Place, from answers: [MessageText]) async {
        guard let sentences = Self.material(answers), tried.insert(place).inserted,
            let index = try? await choose(sentences), sentences.indices.contains(index)
        else { return }
        lines[place] = sentences[index]
    }

    /// The model takes only so much, and the end is the newest.
    private static let mostMaterial = 6000
    /// Anything shorter is read as fast as a sentence of it.
    private static let leastMaterial = 400
    private static let longestSentence = 280

    /// The sentences to choose from, without code, tables and pages; nil if
    /// there's too little to choose.
    static func material(_ answers: [MessageText]) -> [String]? {
        var length = 0
        let sentences = answers.flatMap { $0.blocks.flatMap(sentences) }
            .reversed()
            .prefix {
                length += $0.count
                return length <= mostMaterial
            }
            .reversed()
        guard sentences.map(\.count).reduce(0, +) >= leastMaterial else { return nil }
        // One that leads to what follows says nothing alone.
        let whole = sentences.filter { $0.count <= longestSentence && !$0.hasSuffix(":") }
        return whole.count > 1 ? whole : nil
    }

    private static func sentences(_ block: MessageText.Block) -> [String] {
        switch block {
        case .list(let items): return items.flatMap { $0.blocks.flatMap(sentences) }
        case .paragraph(let text):
            let text = String(text.characters)
            var sentences: [String] = []
            text.enumerateSubstrings(in: text.startIndex..., options: .bySentences) { part, _, _, _ in
                let sentence = part?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                if !sentence.isEmpty { sentences.append(sentence) }
            }
            return sentences
        default: return []
        }
    }

    @Generable
    struct Choice {
        @Guide(description: "The number of the sentence the person has to know first")
        var number: Int
    }

    nonisolated static func onDevice(_ sentences: [String]) async throws -> Int? {
        guard case .available = SystemLanguageModel.default.availability else { return nil }
        let session = LanguageModelSession(
            instructions: """
                A person was away. You choose the one sentence of an agent's report that tells \
                them most: a decision they have to take, else what failed, else the result.
                """)
        let list = sentences.enumerated().map { "\($0.offset + 1). \($0.element)" }
        let choice = try await session.respond(
            to: list.joined(separator: "\n"), generating: Choice.self,
            options: .init(temperature: 0))
        return choice.content.number - 1
    }
}
