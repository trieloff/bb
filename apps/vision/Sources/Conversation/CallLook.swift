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
            /// What the question is about.
            let context: [String]
            /// Where it can be done; anywhere if there are none.
            let devices: [Device]
            var state: DecisionInbox.Card.Item.State
            var answer: String?

            /// What of the context there is to look at.
            var pictures: [String] { context.filter { Showing(onCard: $0) != .recording } }
            /// What the recordings among it are called.
            var recordings: [String] { context.filter { Showing(onCard: $0) == .recording }.map(Showing.name) }

            /// Whether there's anything to look at among the options.
            var hasPictures: Bool { images.contains { Showing(onCard: $0) != .recording } }
            func isRecording(_ option: Int) -> Bool {
                images.indices.contains(option) && Showing(onCard: images[option]) == .recording
            }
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
        /// Whether it slept for the same one before.
        let isAgain: Bool
        /// Nil while it sleeps.
        let woke: Waking?

        struct Waking: Decodable, Equatable, Sendable {
            enum Reason: String, Decodable, Sendable { case time, pull, message }
            let at: Double
            let by: Reason
            /// What was new there.
            let what: String?
        }
    }

    struct GitHub: Decodable, Equatable, Sendable {
        enum Did: String, Decodable, Sendable {
            case opened, merged, queued, ready, closed, commented, seen, listed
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
        enum Subject: String, Decodable, Sendable { case tests, checks, runs }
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

    struct Commits: Decodable, Equatable, Sendable {
        struct Item: Decodable, Equatable, Sendable {
            let subject: String
            let at: Double?
        }
        let items: [Item]
        let count: Int
    }

    /// What git says of the files that aren't committed.
    struct Copy: Decodable, Equatable, Sendable {
        let branch: String?
        let ahead, behind, changed, added, deleted, conflicts: Int
        let folder: String?
    }

    struct Changes: Decodable, Equatable, Sendable {
        struct File: Decodable, Equatable, Sendable {
            let path: String
            let added, removed: Int
            /// Only the two together are known, and about how they're divided.
            let isRough: Bool
        }
        let files: [File]
        let count, added, removed: Int
    }

    struct Build: Decodable, Equatable, Sendable {
        enum Subject: String, Decodable, Sendable { case build, lint, types }
        struct Problem: Decodable, Equatable, Sendable {
            /// "Name.swift:12"
            let place: String
            let text: String
        }
        let of: Subject
        let isFailed: Bool
        let errors, warnings: Int
        let problems: [Problem]
    }

    struct File: Decodable, Equatable, Sendable {
        let path: String
        /// Its name, if it's one, and what it's for.
        let skill, about: String?
        /// The number of the first line.
        let from: Int
        /// What else was read.
        let others: [String]
        let lines: [String]
    }

    struct Tickets: Decodable, Equatable, Sendable {
        struct Item: Decodable, Equatable, Sendable {
            let title: String
            let customer, channel: String?
            let platform: String
            /// Nil for a single message.
            let isResolved: Bool?
            let isUrgent: Bool
            let url: URL?
        }
        let items: [Item]
        let count: Int
    }

    /// Never with what it is.
    struct Secret: Decodable, Equatable, Sendable {
        enum Did: String, Decodable, Sendable { case read, saved, deleted }
        let did: Did
        let name: String
        let vault: String?
    }

    struct Answer: Decodable, Equatable, Sendable {
        struct Field: Decodable, Equatable, Sendable { let name, value: String }
        let host, path: String
        let status: Int?
        let method: String
        let fields: [Field]
    }

    struct Download: Decodable, Equatable, Sendable { let name, host: String }

    struct Several: Decodable, Equatable, Sendable {
        struct Part: Decodable, Equatable, Sendable {
            let sign: String?
            let name: String
            /// Nil if only its name is known.
            let look: CallLook?
        }
        let parts: [Part]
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
    case commits(Commits)
    case copy(Copy)
    case changes(Changes)
    case build(Build)
    case file(File)
    case tickets(Tickets)
    case secret(Secret)
    case answer(Answer)
    case download(Download)
    case several(Several)
}

extension CallLook: Decodable {
    private enum Key: CodingKey { case kind, headline }
    private enum Kind: String, Decodable {
        case threads, decision, snooze, github, results, commit, automation, status, search, page
        case commits, copy, changes, build, file, tickets, secret, answer, download, several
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
            case .commits: .commits(try .init(from: decoder))
            case .copy: .copy(try .init(from: decoder))
            case .changes: .changes(try .init(from: decoder))
            case .build: .build(try .init(from: decoder))
            case .file: .file(try .init(from: decoder))
            case .tickets: .tickets(try .init(from: decoder))
            case .secret: .secret(try .init(from: decoder))
            case .answer: .answer(try .init(from: decoder))
            case .download: .download(try .init(from: decoder))
            case .several: .several(try .init(from: decoder))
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
