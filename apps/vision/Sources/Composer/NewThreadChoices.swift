import Foundation

/// What the person chose last for a new thread, which the next one begins with in every
/// project. It stays on this device. How much an agent may do isn't part of it, as that
/// goes by project.
struct NewThreadChoices: Equatable {
    struct Agent: Codable, Equatable { var model, effort, tier: String? }

    private struct Agents: Codable, Equatable {
        var provider: String?
        /// How each of them answers, by its id.
        var known: [String: Agent] = [:]
    }

    private static let placeKey = "newThreadPlace"
    private static let agentsKey = "newThreadAgents"

    var place: String?
    private var agents: Agents
    var provider: String? { agents.provider }

    init(in settings: UserDefaults) {
        place = settings.string(forKey: Self.placeKey)
        agents =
            settings.data(forKey: Self.agentsKey)
            .flatMap { try? JSONDecoder().decode(Agents.self, from: $0) } ?? Agents()
    }

    func keep(in settings: UserDefaults) {
        settings.set(place, forKey: Self.placeKey)
        settings.set(try? JSONEncoder().encode(agents), forKey: Self.agentsKey)
    }

    /// `provider` is the agent that's shown. Whoever chooses one of its models wants it, too.
    mutating func choose(_ id: String, as choice: Composer.Choice, of provider: String?) {
        guard choice != .mode, let provider = choice == .provider ? id : provider else { return }
        agents.provider = provider
        switch choice {
        case .model: agents.known[provider, default: Agent()].model = id
        case .effort: agents.known[provider, default: Agent()].effort = id
        case .tier: agents.known[provider, default: Agent()].tier = id
        case .provider, .mode: break
        }
    }

    /// The model and reasoning that stood beside a choice were all right with the person.
    /// Without this, they'd be others in each project. A speed can cost more and isn't among
    /// what the page shows, so that has to be chosen.
    mutating func complete(with options: PromptOptions) {
        guard let provider, provider == options.providerId, options.problem == nil, !options.needsDetail
        else { return }
        var agent = agents.known[provider] ?? Agent()
        agent.model = agent.model ?? options.model
        // What a model does that only stands in for the chosen one says nothing.
        guard agent.model == options.model else { return }
        if !options.efforts.isEmpty { agent.effort = agent.effort ?? options.effort }
        agents.known[provider] = agent
    }

    /// The same as bb's code wants it, for one agent. All are nil for someone who never chose.
    func prompt(for provider: String?) -> PromptChoices {
        guard self.provider != nil, let provider else { return PromptChoices() }
        let agent = agents.known[provider]
        return PromptChoices(
            providerId: provider, model: agent?.model, reasoningLevel: agent?.effort,
            serviceTier: agent?.tier)
    }
}
