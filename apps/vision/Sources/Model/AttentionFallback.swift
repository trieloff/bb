import Foundation

/// What waits, for servers whose Decisions plugin has no queue yet, and for
/// those without the plugin.
extension Attention {
    init(inbox: DecisionInbox?, decisions: Decisions?, threads: [ThreadSummary]) {
        let coordinators = decisions?.coordinators ?? [:]
        let byID = Dictionary(threads.map { ($0.id, $0) }) { first, _ in first }
        func coordinator(of id: String) -> Entry.Coordinator? {
            var next: String? = id
            var seen: Set<String> = []
            while let current = next, seen.insert(current).inserted {
                if coordinators[current] != nil {
                    return .init(threadID: current, title: byID[current]?.title ?? "Coordinator")
                }
                next = byID[current]?.familyID
            }
            return nil
        }
        if let inbox {
            entries = inbox.queue(coordinator)
        } else {
            entries = threads.compactMap { thread in
                guard thread.state == .needsYou || thread.state == .failed else { return nil }
                var entry = Entry(
                    id: "thread/\(thread.id)", kind: thread.state == .failed ? .failed : .question,
                    threadID: thread.id, projectID: thread.projectID,
                    projectName: thread.projectName, title: thread.title,
                    coordinator: coordinator(of: thread.id), since: thread.attentionAt,
                    text: thread.title)
                entry.isAnswerable = false
                return entry
            }
        }
        self.coordinators = .init(
            total: coordinators.count,
            working: Self.working(threads, among: Set(coordinators.keys)).count)
        let metrics = coordinators.values.compactMap(\.metrics)
        if !metrics.isEmpty {
            pulls = .init(
                open: metrics.map(\.open).reduce(0, +), draft: metrics.map(\.draft).reduce(0, +),
                failing: metrics.map(\.failing).reduce(0, +))
            issues = metrics.map(\.issues).reduce(0, +)
        }
        self = meant(for: .current)
    }

    /// The coordinators that work, or whose workers do.
    static func working(_ threads: [ThreadSummary], among coordinators: Set<String>) -> Set<String> {
        let parents = Dictionary(threads.map { ($0.id, $0.familyID) }) { first, _ in first }
        var working: Set<String> = []
        for thread in threads where thread.state == .running {
            var next: String? = thread.id
            var seen: Set<String> = []
            while let current = next, seen.insert(current).inserted {
                if coordinators.contains(current) { working.insert(current) }
                next = parents[current] ?? nil
            }
        }
        return working
    }
}

extension DecisionInbox {
    fileprivate func queue(
        _ coordinator: (String) -> Attention.Entry.Coordinator?
    ) -> [Attention.Entry] {
        func entry(
            _ subject: Subject, _ kind: Attention.Entry.Kind, _ id: String, _ text: String
        ) -> Attention.Entry {
            .init(
                id: "\(kind.rawValue)/\(subject.id)/\(id)", kind: kind, threadID: subject.id,
                projectID: subject.projectID, projectName: subject.projectName,
                title: subject.title, coordinator: coordinator(subject.id), since: subject.date,
                text: text)
        }
        var entries = failures.map {
            entry($0.subject, .failed, "", $0.detail ?? "Stopped with an error")
        }
        entries += stalled.map {
            var stuck = entry($0.subject, .stuck, "", "Stopped halfway")
            stuck.detail = $0.excerpt.isEmpty ? nil : $0.excerpt
            return stuck
        }
        entries += inquiries.compactMap { inquiry in
            guard let first = inquiry.questions.first else { return nil }
            var asked = entry(
                inquiry.subject, .question, inquiry.id,
                inquiry.questions.count == 1
                    ? first.prompt : "\(inquiry.questions.count) questions")
            asked.source = .interaction(id: inquiry.id)
            if inquiry.questions.count == 1 {
                asked.options = first.options.map(\.queued)
                asked.recommended = first.options.first(where: \.isRecommended)?.value
                asked.multiSelect = first.multiSelect
                asked.allowsText = first.allowFreeText
            }
            asked.questions = inquiry.questions.map { question in
                .init(
                    id: question.id, prompt: question.prompt, multiSelect: question.multiSelect,
                    allowFreeText: question.allowFreeText, isRequired: question.isRequired,
                    options: question.options.map(\.queued))
            }
            return asked
        }
        entries += approvals.map {
            // This plugin doesn't say what the agent accepts.
            var asked = entry($0.subject, .approval, "", "Needs your approval")
            asked.detail = $0.detail
            return asked
        }
        for card in cards {
            for item in card.items where item.state == .open {
                var open = card.entry(for: item)
                open.coordinator = coordinator(card.subject.id)
                entries.append(open)
            }
        }
        return entries
    }
}

extension DecisionInbox.Card {
    /// One of its things as the Inbox has it.
    func entry(for item: Item) -> Attention.Entry {
        let kind: Attention.Entry.Kind =
            switch item.kind {
            case .question: .question
            case .next: .ready
            case .loose: .loose
            }
        var open = Attention.Entry(
            id: "\(kind.rawValue)/\(subject.id)/\(item.id)", kind: kind, threadID: subject.id,
            projectID: subject.projectID, projectName: subject.projectName, title: subject.title,
            since: subject.date, text: item.text)
        open.source = .card(itemID: item.id)
        open.links = item.links ?? CardLinks()
        open.detail = summary
        open.detailLinks = summaryLinks ?? CardLinks()
        open.devices = item.devices ?? []
        open.contextImages = item.contextImages ?? []
        open.recommended = item.recommended
        open.allowsText = item.kind == .question
        open.options = (item.options ?? []).enumerated().map { index, option in
            let image = item.images.flatMap { $0.indices.contains(index) ? $0[index] : nil }
            return .init(value: option, label: option, image: image.flatMap { $0.isEmpty ? nil : $0 },
                kind: image == nil ? nil : item.showing(index), seconds: item.seconds(index))
        }
        return open
    }
}

extension DecisionInbox.Inquiry.Question.Option {
    fileprivate var queued: Attention.Entry.Option {
        .init(value: value, label: title, description: description)
    }
}

extension ThreadBoard {
    /// What an answer is on a server without the queue; nil if it can't be given
    /// there.
    nonisolated static func request(
        for answer: AttentionAnswer, to entry: Attention.Entry, in inbox: DecisionInbox?
    ) -> Request? {
        let id = entry.threadID
        switch answer.action {
        case .retry: return DecisionCall.retry(id).request
        case .resume: return DecisionCall.resume(id).request
        case .ask: return answer.text.map { message($0, to: id) }
        case .done where entry.kind == .failed: return DecisionCall.dismissFailure(of: id).request
        case .allow, .allowAlways, .deny, .decline, .later: return nil
        case .answer, .run, .done, .handBack: break
        }
        switch entry.source {
        case .thread: return nil
        case .card(let itemID):
            guard let item = inbox?.card(of: id)?.items.first(where: { $0.id == itemID }) else {
                return nil
            }
            let words = [answer.values.joined(separator: ", "), answer.text ?? ""]
                .filter { !$0.isEmpty }.joined(separator: "\n\n")
            let action: DecisionCall.CardAction =
                switch answer.action {
                case .run: .run
                case .done: .done
                // Handing back a step would mean to go ahead with it.
                case .handBack: entry.kind == .ready ? .notNow : .handBack
                default: .answer(words)
                }
            return DecisionCall.act(action, on: item, of: id).request
        case .interaction(let interactionID):
            guard let inquiry = inbox?.inquiries.first(where: { $0.id == interactionID }),
                let first = inquiry.questions.first
            else { return nil }
            let replies =
                answer.replies.isEmpty
                ? [first.id: .init(selected: answer.values, freeText: answer.text)] : answer.replies
            return DecisionCall.answer(
                inquiry,
                with: replies.mapValues { .init(selected: $0.selected, freeText: $0.freeText) }
            ).request
        }
    }

    /// Written to a thread, to be read when it next can.
    nonisolated static func message(_ text: String, to threadID: String) -> Request {
        struct Message: Encodable {
            struct Part: Encodable {
                let type = "text"
                let text: String
                let mentions: [String] = []
            }
            let input: [Part]
            let mode = "auto"
        }
        return Request(
            method: "POST", path: "threads/\(threadID)/send",
            body: try? JSONEncoder().encode(Message(input: [.init(text: text)])))
    }
}
