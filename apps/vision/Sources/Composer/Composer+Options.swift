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
        let provider = chosen.providerId ?? conversation()?.about?.providerID
        // A new thread goes to its project's usual agent, which has to be known first.
        let usual = provider == nil ? await Self.provider(in: defaults) : provider
        let offered = await server.perhaps(
            "system/execution-options", optionQuery(provider: usual, model: chosen.model),
            age: .seconds(60))
        let latest = await (settings, defaults)
        guard read == optionReads else { return }
        self.settings = latest.0 ?? self.settings
        self.defaults = latest.1
        if let offered { self.offered = offered }
        await describe()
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
        var own = chosen
        own.providerId = nil
        let provider =
            chosen.providerId ?? conversation()?.about?.providerID ?? Self.provider(in: defaults)
        let options = try? await engine.options(
            .init([
                "options": .raw(offered), "providerId": .of(provider), "defaults": .raw(defaults),
                "chosen": .of(own), "isPermissionFixed": .of(false),
                "allowsTiers": .of(settings?.allowsTiers ?? true), "isNew": .of(start != nil),
            ]))
        guard let options else { return }
        if options != self.options { self.options = options }
        await start?.leavePlace(toAgent: options.choosesPlace)
    }

    enum Choice: Equatable { case provider, model, effort, mode, tier }

    func choose(_ id: String, as choice: Choice) {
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
