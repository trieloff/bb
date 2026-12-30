import Foundation

extension NewThreadChoices {
    typealias Ask = @MainActor (_ path: String, _ query: [URLQueryItem]) async throws -> Data

    private struct Offers: Decodable {
        struct Provider: Decodable {
            struct Capabilities: Decodable { let permissionModes: [String]? }
            let id: String
            let available: Bool
            let capabilities: Capabilities?
        }
        struct Model: Decodable {
            struct Effort: Decodable { let reasoningEffort: String }
            let model: String
            let supportedReasoningEfforts: [Effort]
            let defaultReasoningEffort: String?
        }
        struct Problem: Decodable {}
        let providers: [Provider]
        let models: [Model]
        let selectedOnlyModels: [Model]?
        let modelLoadError: Problem?
    }

    private struct Usual: Decodable { let permissionMode: String? }

    /// Who answers a thread that begins without its page, as the server takes it. Empty leaves
    /// that to the project: if nothing was chosen, or it can't be had there. The server has to
    /// be asked, as it would take a model that doesn't exist.
    @MainActor
    func terms(in project: String, ask: Ask) async -> [String: Any] {
        guard let provider else { return [:] }
        let agent = agents.known[provider]
        let query = [("providerId", provider), ("selectedModel", agent?.model), ("projectId", project)]
            .compactMap { name, value in value.map { URLQueryItem(name: name, value: $0) } }
        guard let answer = try? await ask("system/execution-options", query),
            let offers = try? JSONDecoder().decode(Offers.self, from: answer),
            let offered = offers.providers.first(where: { $0.id == provider && $0.available }),
            let last = try? await ask("projects/\(project)/default-execution-options", [])
        else { return [:] }
        let usual: Usual?
        do {
            // It's "null" before the project's first thread.
            usual = try JSONDecoder().decode(Usual?.self, from: last)
        } catch {
            return [:]
        }
        var terms = ["providerId": provider]
        if let model = agent?.model {
            guard offers.modelLoadError == nil,
                let found = (offers.models + (offers.selectedOnlyModels ?? [])).first(where: { $0.model == model })
            else { return [:] }
            terms["model"] = model
            let efforts = found.supportedReasoningEfforts.map(\.reasoningEffort)
            let fits = agent?.effort.map { efforts.isEmpty || efforts.contains($0) } ?? false
            terms["reasoningLevel"] = fits ? agent?.effort : found.defaultReasoningEffort
        }
        // For another agent than its usual one, the server would forget the project's.
        if let mode = usual?.permissionMode {
            if let modes = offered.capabilities?.permissionModes, !modes.contains(mode) { return [:] }
            terms["permissionMode"] = mode
        }
        var all: [String: Any] = terms
        all["executionInputSources"] = terms.mapValues { _ in "explicit" }
        return all
    }
}
