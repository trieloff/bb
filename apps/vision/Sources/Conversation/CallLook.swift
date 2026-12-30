import Foundation

/// What a call did, if that's known well enough to show more than what it printed.
enum CallLook: Equatable, Sendable {
    struct Threads: Decodable, Equatable, Sendable {
        enum Did: String, Decodable, Sendable { case started, told, archived, stopped, waited, read }
        struct Thread: Decodable, Equatable, Sendable {
            let id: String
            /// As the call has it. The board may know better.
            let title: String?
        }
        let did: Did
        let threads: [Thread]
        /// What was said to it.
        let text: String?
    }

    /// A card for the person, and what they said to it in the thread.
    struct Decision: Decodable, Equatable, Sendable {
        struct Item: Decodable, Equatable, Sendable {
            let kind: DecisionInbox.Card.Item.Kind
            let text: String
            let options: [String]
            let recommended: String?
            /// One per option: addresses, or files on the thread's machine.
            let images: [String]
            var state: DecisionInbox.Card.Item.State
            var answer: String?
        }
        let summary: String
        var items: [Item]
        /// Whether the thread put up another one since.
        let isReplaced: Bool
    }

    struct Snooze: Decodable, Equatable, Sendable {
        let until: Double
        /// The pull request that ends it sooner.
        let pull: URL?
    }

    struct GitHub: Decodable, Equatable, Sendable {
        enum Did: String, Decodable, Sendable {
            case opened, merged, queued, ready, closed, commented, seen
            /// Off to be merged, without a word on what came of it.
            case sent
        }
        struct Item: Decodable, Equatable, Sendable {
            enum Sort: String, Decodable, Sendable { case pull, issue }
            let sort: Sort
            let number: Int
            /// "owner/name", if the call says so.
            let repo, title: String?
        }
        let did: Did
        let items: [Item]
        /// Where it was called, which is mostly named after the repository.
        let folder: String?
    }

    struct Results: Decodable, Equatable, Sendable {
        enum Subject: String, Decodable, Sendable { case tests, checks }
        let of: Subject
        let passed, failed, running, skipped: Int
        let failures: [String]
        var total: Int { passed + failed + running + skipped }
    }

    struct Commit: Decodable, Equatable, Sendable {
        let subject: String
        let files: Int?
        let added, removed: Int
        /// The one it was pushed to.
        let branch: String?
    }

    struct Automation: Decodable, Equatable, Sendable {
        enum Did: String, Decodable, Sendable { case created, changed }
        let did: Did
        let id, name, schedule: String?
        let next: Double?
    }

    struct Search: Decodable, Equatable, Sendable {
        struct Page: Decodable, Equatable, Sendable {
            let title: String
            let url: URL
        }
        let query: String
        let pages: [Page]
    }

    /// Pages of the web it read or opened.
    struct Page: Decodable, Equatable, Sendable {
        enum Did: String, Decodable, Sendable { case read, opened }
        struct Address: Decodable, Equatable, Sendable {
            let url: URL
            let title: String?
        }
        let did: Did
        let pages: [Address]
        /// What the agent wanted to know of it.
        let asked: String?
    }

    case threads(Threads)
    case decision(Decision)
    case snooze(Snooze)
    case github(GitHub)
    case results(Results)
    case commit(Commit)
    case automation(Automation)
    /// The line a coordinator has for the person.
    case status(String)
    case search(Search)
    case page(Page)
}

extension CallLook: Decodable {
    private enum Key: CodingKey { case kind, headline }
    private enum Kind: String, Decodable {
        case threads, decision, snooze, github, results, commit, automation, status, search, page
    }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: Key.self)
        self =
            switch try values.decode(Kind.self, forKey: .kind) {
            case .threads: .threads(try .init(from: decoder))
            case .decision: .decision(try .init(from: decoder))
            case .snooze: .snooze(try .init(from: decoder))
            case .github: .github(try .init(from: decoder))
            case .results: .results(try .init(from: decoder))
            case .commit: .commit(try .init(from: decoder))
            case .automation: .automation(try .init(from: decoder))
            case .status: .status(try values.decode(String.self, forKey: .headline))
            case .search: .search(try .init(from: decoder))
            case .page: .page(try .init(from: decoder))
            }
    }
}

// MARK: - Decisions

extension CallLook.Decision {
    enum Standing: Equatable {
        /// It only took the one before away.
        case nothing
        case open, answered, done, replaced, closed
    }

    /// Whether it's the one the thread has up now.
    func isCurrent(_ card: DecisionInbox.Card?, postedAt: Double) -> Bool {
        guard let card, card.summary == summary else { return false }
        return abs(Double(card.subject.date.milliseconds) - postedAt) < 60_000
    }

    /// With what the person did since, which the board has before the thread does.
    func joined(with card: DecisionInbox.Card) -> Self {
        var decision = self
        for index in items.indices {
            let known = card.items.first { $0.kind == items[index].kind && $0.text == items[index].text }
            guard let known else { continue }
            decision.items[index].state = known.state
            decision.items[index].answer = known.answer ?? items[index].answer
        }
        return decision
    }

    func standing(isCurrent: Bool) -> Standing {
        if items.isEmpty { return .nothing }
        if !items.contains(where: { $0.state == .open }) {
            return items.contains { $0.kind == .question } ? .answered : .done
        }
        if isCurrent { return .open }
        return isReplaced ? .replaced : .closed
    }

    /// What matters most of it: the first question that's still open, or was asked.
    var question: Item? {
        let questions = items.filter { $0.kind == .question }
        return questions.first { $0.state == .open } ?? questions.first
    }
}
