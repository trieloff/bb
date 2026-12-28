import Foundation

/// Earlier messages, for going through them with the arrow keys.
struct PastMessages {
    let drafts: [MessageDraft]
    /// How far back; 0 is what was written before looking.
    var step = 0
    let own: MessageDraft
}

extension Composer {
    /// How long to wait for the next letter before asking the server.
    private static let pause = Duration.milliseconds(120)
    private static let most = "16"

    // MARK: - Suggesting

    /// Looks whether what's before the cursor wants something suggested.
    func lookUp() {
        guard isEditing, written.from == written.to else { return stopSuggesting() }
        let next = SuggestionMatch.find(
            in: written.parts, at: written.from,
            commands: Set((options?.triggers ?? ["/"]).compactMap(\.first)))
        guard next != found else { return }
        found = next
        guard let next else { return stopSuggesting() }
        if let declined, declined.trigger == next.trigger, declined.start == next.start { return }
        declined = nil
        lookup?.cancel()
        lookup = Task { await suggest(for: next) }
    }

    func stopSuggesting() {
        lookup?.cancel()
        lookup = nil
        found = nil
        if suggestions != nil { suggestions = nil }
    }

    /// The person doesn't want any for this word.
    private func decline() {
        declined = found
        lookup?.cancel()
        suggestions = nil
    }

    private func suggest(for found: SuggestionMatch.Found) async {
        guard let engine = try? await TimelineEngine.forPrompts() else { return }
        if found.isCommand {
            let commands = await commands()
            show(
                try? await engine.commands(
                    .init([
                        "trigger": .of(String(found.trigger)), "query": .of(found.query),
                        "isNew": .of(start != nil), "commands": .raw(commands),
                        "options": .raw(offered), "providerId": .of(options?.providerId),
                    ])), for: found)
            return
        }
        // Threads are here already, files take a moment.
        await server.learnThreads(with: engine)
        if suggestions == nil {
            show(try? await engine.mentions(question(found, Finds())), for: found, isAll: false)
        }
        try? await Task.sleep(for: Self.pause)
        guard !Task.isCancelled else { return }
        let finds = await finds(found)
        guard !Task.isCancelled else { return }
        show(try? await engine.mentions(question(found, finds)), for: found)
    }

    private func show(
        _ groups: [PromptSuggestions.Group]?, for found: SuggestionMatch.Found, isAll: Bool = true
    ) {
        guard !Task.isCancelled, found == self.found else { return }
        let groups = groups ?? []
        guard groups.isEmpty else {
            let first = groups.first?.items.first?.id
            suggestions = PromptSuggestions(groups: groups, current: first)
            return
        }
        guard isAll else { return }
        if found.query.isEmpty {
            suggestions = found.isCommand ? nil : PromptSuggestions(groups: [], note: "Type a name")
        } else {
            // With more than a word it's likely a sentence.
            suggestions =
                found.query.contains(" ")
                ? nil : PromptSuggestions(groups: [], note: "Nothing found")
        }
    }

    private struct Finds {
        var paths = "[]"
        var storage = "[]"
        var plugins = "[]"
    }

    private func question(_ found: SuggestionMatch.Found, _ finds: Finds) -> PromptQuestion {
        struct File: Encodable { let path, name, type: String }
        let files = attachments.map {
            File(path: $0.path, name: $0.name, type: $0.isPicture ? "localImage" : "localFile")
        }
        return .init([
            "server": .of(server.id), "trigger": .of(String(found.trigger)),
            "query": .of(found.query), "threadId": .of(threadID), "projectId": .of(projectID),
            "environmentId": .of(environmentID), "attachments": .of(files),
            "paths": .raw(finds.paths), "storage": .raw(finds.storage),
            "plugins": .raw(finds.plugins),
        ])
    }

    private var threadID: String? {
        if case .thread(let thread) = place { thread.threadID } else { nil }
    }

    /// What the server and its plugins find.
    private func finds(_ found: SuggestionMatch.Found) async -> Finds {
        let query = found.query.trimmingCharacters(in: .whitespaces)
        var finds = Finds()
        guard !query.isEmpty else { return finds }
        async let plugins = pluginFinds(query, found.trigger)
        if found.trigger == "@" {
            async let paths = paths(query)
            async let storage = storage(query)
            finds.paths = await paths
            finds.storage = await storage
        }
        finds.plugins = await plugins
        return finds
    }

    private func pathQuery(_ query: String) -> [String: String?] {
        ["query": query, "limit": Self.most, "includeFiles": "true", "includeDirectories": "true"]
    }

    private func paths(_ query: String) async -> String {
        let values = pathQuery(query)
        if let environmentID {
            let path = "environments/\(environmentID)/paths"
            async let own = server.perhaps(path, values.merging(["folders": "main"]) { $1 })
            async let more = server.perhaps(path, values.merging(["folders": "extra"]) { $1 })
            return await Self.list("paths", in: [own, more])
        }
        guard let projectID else { return "[]" }
        let host = start?.places?.machine
        return await Self.list(
            "paths",
            in: [server.perhaps("projects/\(projectID)/paths", values.merging(["hostId": host]) { $1 })])
    }

    private func storage(_ query: String) async -> String {
        guard let threadID else { return "[]" }
        return await Self.list(
            "paths",
            in: [server.perhaps("threads/\(threadID)/thread-storage/paths", pathQuery(query))])
    }

    private func pluginFinds(_ query: String, _ trigger: Character) async -> String {
        let answer = await server.perhaps(
            "plugins/mentions/search",
            [
                "q": query, "trigger": String(trigger), "projectId": projectID,
                "threadId": threadID,
            ])
        // One in each line.
        let lines = (answer ?? "").split(separator: "\n").filter { $0.hasPrefix("{") }
        return "[" + lines.joined(separator: ",") + "]"
    }

    private func commands() async -> String {
        guard let projectID, let provider = options?.providerId else { return "[]" }
        let host = environmentID == nil ? start?.places?.machine : nil
        return await Self.list(
            "commands",
            in: [
                server.perhaps(
                    "projects/\(projectID)/commands",
                    ["provider": provider, "environmentId": environmentID, "hostId": host],
                    age: .seconds(60))
            ])
    }

    /// The lists the answers have under that name, as one.
    private static func list(_ name: String, in answers: [String?]) -> String {
        let all = answers.compactMap(\.self).flatMap { answer -> [Any] in
            let value = try? JSONSerialization.jsonObject(with: Data(answer.utf8))
            return (value as? [String: Any])?[name] as? [Any] ?? []
        }
        return (try? JSONSerialization.data(withJSONObject: all))
            .map { String(decoding: $0, as: UTF8.self) } ?? "[]"
    }

    // MARK: - Taking one

    func take(_ item: PromptSuggestions.Item) {
        guard let found else { return }
        let mention = MessageDraft.part(item.text, item.resource)
        let parts = written.parts
        // One space after it, unless there's one.
        let next = parts.slice(found.end..<(found.end + 1))
        let hasSpace = if case .text(let text)? = next.first { text == " " } else { false }
        write(
            parts.replacing(found.start..<found.end, with: hasSpace ? [mention] : [mention, .text(" ")]),
            cursor: found.start + 2)
        stopSuggesting()
        save()
        if item.submits { submit() }
    }

    /// Begins the message with one of the agent's commands, or has them listed.
    func begin(with action: PromptOptions.Action) {
        guard action.isCommand else { return insert(action.text) }
        requestFocus(true)
        if case .text(let text)? = written.parts.first, text.hasPrefix(action.text) { return }
        let words = [MessageDraft.Part.text(action.text)]
        write(words.joined(with: written.parts), cursor: words.length + written.from)
        save()
    }

    // MARK: - Keys

    enum Key { case enter, tab, escape, up, down }

    /// Answers whether the key meant something.
    func press(_ key: Key) -> Bool {
        switch key {
        case .enter, .tab:
            guard let suggestions,
                let item = suggestions.items.first(where: { $0.id == suggestions.current })
            else { return false }
            take(item)
            return true
        case .escape:
            if tray.isOpen { tray.close() } else if suggestions == nil { requestFocus(false) } else { decline() }
            return true
        case .up: return move(by: -1)
        case .down: return move(by: 1)
        }
    }

    private func move(by step: Int) -> Bool {
        if let items = suggestions?.items, !items.isEmpty {
            let index = items.firstIndex { $0.id == suggestions?.current } ?? 0
            suggestions?.current = items[(index + step + items.count) % items.count].id
            return true
        }
        return lookBack(by: -step)
    }

    /// Goes through the messages sent before, from an empty box.
    private func lookBack(by step: Int) -> Bool {
        if var past {
            past.step = min(max(past.step + step, 0), past.drafts.count)
            show(past.step == 0 ? past.own : past.drafts[past.step - 1])
            self.past = past.step == 0 ? nil : past
            save()
            return true
        }
        guard step > 0, !hasMessage else { return false }
        Task {
            let path = threadID.map { "threads/\($0)" } ?? projectID.map { "projects/\($0)" }
            guard let path, let answer = await server.perhaps("\(path)/prompt-history"),
                let engine = try? await TimelineEngine.forPrompts(),
                let drafts = try? await engine.history(answer), !drafts.isEmpty, !hasMessage
            else { return }
            past = PastMessages(drafts: drafts.map { MessageDraft(stored: $0) }, own: message)
            _ = lookBack(by: 1)
        }
        return true
    }
}
