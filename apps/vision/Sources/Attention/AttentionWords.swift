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

    /// What's at stake: who waits, and since when.
    func standing(at now: Date = .now) -> String {
        let time = since.moment(from: now)
        if kind == .stuck { return time }
        if waiting > 0 { return "\(waiting) waiting, \(time)" }
        // Which of its workers it's about.
        return isWorkers ? "\(title), \(time)" : time
    }

    /// The same for VoiceOver, where nothing beside the time says what it means.
    func spokenStanding(at now: Date = .now) -> String {
        let time = since.moment(from: now)
        if kind == .stuck { return "Silent since \(time)" }
        if waiting > 0 { return "\(waiting) waiting since \(time)" }
        return isWorkers ? "\(title), since \(time)" : "Since \(time)"
    }

    /// The second line of a chip.
    func brief(at now: Date = .now) -> String {
        switch kind {
        case .stuck: since.span(until: now)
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

extension Date {
    /// "14:29" today, "Monday" this week, and the day before that.
    func moment(
        from now: Date, in calendar: Calendar = .current, for locale: Locale = .autoupdatingCurrent
    ) -> String {
        if calendar.isDate(self, inSameDayAs: now) {
            return formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: locale))
        }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
            calendar.isDate(self, inSameDayAs: yesterday)
        {
            return "yesterday"
        }
        // The same weekday a week ago would sound like today.
        if let days = calendar.dateComponents([.day], from: self, to: now).day, days < 6 {
            return formatted(.dateTime.weekday(.wide).locale(locale))
        }
        return formatted(.dateTime.day().month(.abbreviated).locale(locale))
    }

    /// "48 min", "3 h" or "2 days".
    func span(until now: Date) -> String {
        let minutes = max(0, Int(now.timeIntervalSince(self) / 60))
        if minutes < 90 { return "\(max(1, minutes)) min" }
        let hours = Int((Double(minutes) / 60).rounded())
        if hours < 36 { return "\(hours) h" }
        return "\(Int((Double(hours) / 24).rounded())) days"
    }
}
