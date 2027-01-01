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
    /// For less than what's written, of which most won't do.
    private static let mostLoosely = "100"
    /// How many answers to keep for the next letter.
    private static let mostFinds = 4

    // MARK: - Suggesting

    /// Looks whether what's before the cursor wants something suggested.
    func lookUp() {
        guard isEditing, written.from == written.to else { return stopSuggesting() }
        let next = SuggestionMatch.find(
            in: written.parts, at: written.from,
            commands: Set((options?.triggers ?? ["/"]).compactMap(\.first)))
        guard next != found else { return }
        found = next
        guard let next else {
            declined = nil
            return stopSuggesting()
        }
        // Whoever takes the word out again begins another.
        if next.query.isEmpty { declined = nil }
        if let declined, declined.trigger == next.trigger, declined.start == next.start { return }
        declined = nil
        lookup?.cancel()
        isTaking = false
        lookup = Task { await suggest(for: next) }
    }

    func stopSuggesting() {
        lookup?.cancel()
        lookup = nil
        found = nil
        finds = []
        isTaking = false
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
        let archive = Task { await server.learnArchived(with: engine) }
        let earlier = finds
        let ask = { (finds: [Finds], isAll: Bool) in
            try? await engine.mentions(self.question(found, finds, isAll: isAll))
        }
        show(await ask(earlier, false), for: found, isAll: false)
        try? await Task.sleep(for: Self.pause)
        guard !Task.isCancelled else { return }
        var finds = [await finds(found.query, found.trigger)] + earlier
        await archive.value
        guard !Task.isCancelled else { return }
        let words = try? await engine.looserWords(question(found, finds, isAll: false))
        if let words, !words.isEmpty {
            show(await ask(finds, false), for: found, isAll: false)
            async let one = self.finds(words[0], found.trigger, most: Self.mostLoosely)
            async let other =
                words.count > 1
                ? self.finds(words[1], found.trigger, most: Self.mostLoosely) : nil
            finds += await [one, other].compactMap(\.self)
            guard !Task.isCancelled else { return }
        }
        self.finds = Array(finds.prefix(Self.mostFinds))
        show(await ask(finds, true), for: found)
    }

    private func show(
        _ answer: PromptSuggestions.Answer?, for found: SuggestionMatch.Found, isAll: Bool = true
    ) {
        guard !Task.isCancelled, found == self.found else { return }
        let groups = answer?.groups ?? []
        guard groups.isEmpty else {
            // What's chosen stays that, whatever comes after it.
            let current = shown(for: found)?.current ?? groups.first?.items.first?.id
            let next = PromptSuggestions(groups: groups, current: current, about: found, isAll: isAll)
            if next != suggestions { suggestions = next }
            if isTaking { _ = press(.enter) }
            return
        }
        guard isAll else {
            // With more than a word it's likely a sentence.
            if answer?.isLate != true, found.query.contains(" ") { suggestions = nil }
            return
        }
        isTaking = false
        if found.query.isEmpty {
            suggestions =
                found.isCommand
                ? nil : PromptSuggestions(groups: [], note: "Type a name", about: found)
        } else {
            suggestions =
                found.query.contains(" ")
                ? nil : PromptSuggestions(groups: [], note: "Nothing found", about: found)
        }
    }

    private func shown(for found: SuggestionMatch.Found) -> PromptSuggestions? {
        suggestions?.about == found ? suggestions : nil
    }

    /// What the server and its plugins found, as JSON.
    struct Finds {
        let asked: String
        var paths = "[]"
        var storage = "[]"
        var plugins = "[]"

        fileprivate var json: String {
            PromptQuestion([
                "asked": .of(asked), "paths": .raw(paths), "storage": .raw(storage),
                "plugins": .raw(plugins),
            ]).json
        }
    }

    private func question(
        _ found: SuggestionMatch.Found, _ finds: [Finds], isAll: Bool
    ) -> PromptQuestion {
        struct File: Encodable { let path, name, type: String }
        let files = attachments.map {
            File(path: $0.path, name: $0.name, type: $0.isPicture ? "localImage" : "localFile")
        }
        return .init([
            "server": .of(server.id), "trigger": .of(String(found.trigger)),
            "query": .of(found.query), "threadId": .of(threadID), "projectId": .of(projectID),
            "environmentId": .of(environmentID), "attachments": .of(files), "coordinators": .of(coordinators()),
            "finds": .raw("[\(finds.map(\.json).joined(separator: ","))]"),
            "shown": .of(shown(for: found)?.items.map(\.id) ?? []), "isAll": .of(isAll),
        ])
    }

    private var threadID: String? {
        if case .thread(let thread) = place { thread.threadID } else { nil }
    }

    /// What the server and its plugins find. A capital letter would have the server
    /// tell capitals and small letters apart.
    private func finds(
        _ query: String, _ trigger: Character, most: String = most
    ) async -> Finds {
        let query = query.trimmingCharacters(in: .whitespaces).lowercased()
        var finds = Finds(asked: query)
        guard !query.isEmpty else { return finds }
        async let plugins = pluginFinds(query, trigger)
        if trigger == "@" {
            let values = [
                "query": query, "limit": most, "includeFiles": "true",
                "includeDirectories": "true",
            ]
            async let paths = paths(values)
            async let storage = storage(values)
            finds.paths = await paths
            finds.storage = await storage
        }
        finds.plugins = await plugins
        return finds
    }

    private func paths(_ values: [String: String?]) async -> String {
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

    private func storage(_ values: [String: String?]) async -> String {
        guard let threadID else { return "[]" }
        return await Self.list(
            "paths", in: [server.perhaps("threads/\(threadID)/thread-storage/paths", values)])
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
            // These may be for what was there a letter ago.
            isTaking = suggestions.about.map { $0 != found } ?? false
            if !isTaking { take(item) }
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
