import Foundation

/// Who answers, and how: what the server offers for the thread, and what the
/// person chose of that for the next message.
extension Composer {
    var projectID: String? {
        switch place {
        case .newThread: start?.projectID
        case .thread(let thread):
            conversation()?.about?.projectID ?? thread.projectID
        }
    }

    var environmentID: String? { conversation()?.about?.environmentID }

    /// Asks the server for all there is to choose.
    func readOptions() async {
        optionReads += 1
        let read = optionReads
        async let settings = server.settings()
        async let defaults = readDefaults()
        let preferred = start?.choices.provider
        var provider = chosen.providerId ?? conversation()?.about?.providerID ?? preferred
        // Who never chose gets the project's usual agent, which has to be known first.
        if provider == nil { provider = await Self.provider(in: defaults) }
        var offered = await readOffers(of: provider)
        // Where the chosen one isn't offered, the usual one does this once.
        if let preferred, let first = offered, !Self.offers(preferred, in: first) {
            provider = await Self.provider(in: defaults)
            if provider != preferred { offered = await readOffers(of: provider) }
        }
        let latest = await (settings, defaults)
        guard read == optionReads else { return }
        self.settings = latest.0 ?? self.settings
        self.defaults = latest.1
        if let offered {
            self.offered = offered
            offeredProvider = provider
        }
        await describe()
    }

    private func readOffers(of provider: String?) async -> String? {
        await server.perhaps(
            "system/execution-options",
            optionQuery(provider: provider, model: choices(for: provider).model), age: .seconds(60))
    }

    private nonisolated static func offers(_ provider: String, in offered: String) -> Bool {
        struct Offers: Decodable {
            struct Provider: Decodable { let id: String, available: Bool }
            let providers: [Provider]
        }
        let offers = try? JSONDecoder().decode(Offers.self, from: Data(offered.utf8))
        return offers?.providers.contains { $0.id == provider && $0.available } ?? false
    }

    /// What the person chose, as far as it's about that agent.
    func choices(for provider: String?) -> PromptChoices {
        guard let start else { return chosen }
        var choices = start.choices.prompt(for: provider)
        choices.permissionMode = chosen.permissionMode
        return choices
    }

    private func readDefaults() async -> String? {
        switch place {
        case .thread(let thread):
            await server.perhaps("threads/\(thread.threadID)/default-execution-options")
        case .newThread:
            if let projectID {
                await server.perhaps("projects/\(projectID)/default-execution-options")
            } else {
                nil
            }
        }
    }

    private nonisolated static func provider(in defaults: String?) -> String? {
        struct Defaults: Decodable { let providerId: String? }
        return defaults.flatMap {
            try? JSONDecoder().decode(Defaults.self, from: Data($0.utf8)).providerId
        }
    }

    private func optionQuery(provider: String?, model: String?) -> [String: String?] {
        var query: [String: String?] = ["providerId": provider, "selectedModel": model]
        if let environmentID {
            query["environmentId"] = environmentID
        } else {
            query["projectId"] = projectID
            query["hostId"] = start?.places?.machine
        }
        return query
    }

    /// Puts the server's answers into words.
    private func describe() async {
        guard let offered, let engine = try? await TimelineEngine.forPrompts() else { return }
        let provider =
            start != nil
            ? offeredProvider
            : chosen.providerId ?? conversation()?.about?.providerID ?? Self.provider(in: defaults)
        var own = choices(for: provider)
        own.providerId = nil
        let options = try? await engine.options(
            .init([
                "options": .raw(offered), "providerId": .of(provider), "defaults": .raw(defaults),
                "chosen": .of(own), "isPermissionFixed": .of(false),
                "allowsTiers": .of(settings?.allowsTiers ?? true), "isNew": .of(start != nil),
            ]))
        guard let options else { return }
        if options != self.options { self.options = options }
        if projectID != nil { start?.choices.complete(with: options) }
        await start?.leavePlace(toAgent: options.choosesPlace)
    }

    enum Choice: Equatable { case provider, model, effort, mode, tier }

    func choose(_ id: String, as choice: Choice) {
        if let start, choice != .mode { return choose(id, as: choice, for: start) }
        let before = chosen
        switch choice {
        case .provider: chosen = PromptChoices(providerId: id, permissionMode: chosen.permissionMode)
        case .model: chosen.model = id
        case .effort: chosen.reasoningLevel = id
        case .mode: chosen.permissionMode = id
        case .tier: chosen.serviceTier = id
        }
        guard chosen != before else { return }
        Task {
            if choice == .provider { return await readOptions() }
            await describe()
            if options?.needsDetail == true, choice == .model { await readOptions() }
        }
    }

    private func choose(_ id: String, as choice: Choice, for start: ThreadStart) {
        let before = start.choices
        start.choices.choose(id, as: choice, of: options?.providerId)
        guard start.choices != before else { return }
        let isAnother = start.choices.provider != before.provider
        Task {
            if isAnother { return await readOptions() }
            await describe()
            if options?.needsDetail == true, choice == .model { await readOptions() }
        }
    }

    /// The thread has now what was chosen.
    func settleOptions() async {
        guard chosen != PromptChoices() else { return }
        let sent = chosen
        let latest = await readDefaults()
        guard let latest, latest != "null", chosen == sent else { return }
        defaults = latest
        chosen = PromptChoices()
        await describe()
    }
}
