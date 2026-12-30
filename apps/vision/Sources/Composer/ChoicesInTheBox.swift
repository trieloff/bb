import Foundation

/// How the page for a new thread learns what's chosen, and begins with it.
extension NewThreadChoices {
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
