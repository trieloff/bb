import Foundation

/// What's said of an entry, in the same words everywhere.
extension Attention.Entry {
    /// Who wants what: "Harbor asks".
    var headline: String {
        switch kind {
        case .question: "\(name) asks"
        case .secret: "\(name) needs a key"
        case .approval: "\(name) asks first"
        case .plan: "\(name) has a plan"
        case .ready: "\(name) can start"
        case .stuck: "\(name) is stuck"
        case .failed: isWorkers ? "\(name)’s worker failed" : "\(name) failed"
        case .loose: Word.forYou
        }
    }

    /// What's at stake: who waits, and for how long.
    func standing(at now: Date = .now) -> String {
        let time = time(at: now)
        if kind == .stuck { return time }
        if waiting > 0 { return "\(Word.waiting(waiting)), \(time)" }
        // Which of its workers it's about.
        return isWorkers ? "\(title), \(time)" : time
    }

    /// The same for VoiceOver, where nothing beside the time says what it means.
    func spokenStanding(at now: Date = .now) -> String {
        let time = time(at: now)
        if kind == .failed { return standing(at: now) }
        if kind == .stuck { return "Silent for \(time)" }
        if waiting > 0 { return "\(Word.waiting(waiting)) for \(time)" }
        return isWorkers ? "\(title), for \(time)" : "For \(time)"
    }

    /// The second line of a chip.
    func brief(at now: Date = .now) -> String {
        switch kind {
        case .stuck: time(at: now)
        case .failed: "Failed"
        case .question where (questions?.count ?? 0) > 1: "\(questions?.count ?? 0) questions"
        case .question where waiting > 0: waiting == 1 ? "1 waits" : "\(waiting) wait"
        case .question: short ?? "Asks you"
        case .secret: "Needs a key"
        case .approval: short ?? "Asks first"
        case .plan: "Read a plan"
        case .ready: short ?? "Can start"
        case .loose: short ?? Word.forYou
        }
    }

    /// Whether it's about a thread that works for a coordinator.
    var isWorkers: Bool { coordinator.map { $0.threadID != threadID } ?? false }
}

extension Attention.Stop {
    var name: String {
        switch self {
        case .one(let entry): entry.name
        case .loose: Word.forYou
        }
    }

    /// The same with how many there are: "For you 3".
    var label: String {
        switch self {
        case .one(let entry): entry.name
        case .loose(let entries): Word.forYou(entries.count)
        }
    }

    var headline: String {
        switch self {
        case .one(let entry): entry.headline
        case .loose: label
        }
    }

    /// Nil for a list, which says it itself.
    var title: String? {
        switch self {
        case .one(let entry): entry.text
        case .loose: nil
        }
    }

    /// Those in its title.
    var links: CardLinks? { if case .one(let entry) = self { entry.links } else { nil } }

    func brief(at now: Date = .now) -> String {
        switch self {
        case .one(let entry): entry.brief(at: now)
        case .loose(let entries): entries.first.map { $0.short ?? $0.text } ?? ""
        }
    }
}

extension Attention {
    /// What's said when nothing waits: "9 at work, 3 merged".
    var calm: String {
        [Word.atWork(coordinators.working), merged]
            .compactMap(\.self).joined(separator: ", ")
    }

    /// What landed within the last hour; nil if nothing did.
    var merged: String? { mergedLastHour.flatMap { $0 > 0 ? "\($0) merged" : nil } }
}
