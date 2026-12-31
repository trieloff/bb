import Foundation

/// What waits for the person, as the Decisions plugin lists it on bb's homepage.
struct DecisionInbox: Equatable, Sendable {
    /// The thread an entry is about.
    struct Subject: Hashable, Sendable {
        let id: String
        let projectID: String
        let projectName: String?
        let title: String
        /// Since when it waits.
        let date: Date
    }

    struct Failure: Equatable, Sendable {
        let subject: Subject
        let detail: String?
        let isArchived: Bool
        /// The thread it worked for.
        let parentTitle: String?
    }

    /// Questions an agent asked in one go, which want one answer.
    struct Inquiry: Equatable, Sendable {
        struct Question: Equatable, Sendable, Decodable, Identifiable {
            struct Option: Equatable, Sendable, Decodable, Identifiable {
                let value: String
                let label: String
                let description: String?
                var id: String { value }

                /// Agents say so in the label.
                private var mark: Range<String.Index>? {
                    label.range(
                        of: #"\s*\(recommended\)\s*$"#,
                        options: [.regularExpression, .caseInsensitive])
                }
                var isRecommended: Bool { mark != nil }
                var title: String { mark.map { String(label[..<$0.lowerBound]) } ?? label }
            }
            let id: String
            let prompt: String
            let multiSelect: Bool
            let allowFreeText: Bool
            /// Whether there has to be an answer, as there does if it isn't said.
            var isRequired: Bool?
            let options: [Option]
        }

        struct Answer: Equatable, Sendable, Encodable {
            var selected: [String] = []
            var freeText: String?
            var isEmpty: Bool { selected.isEmpty && freeText == nil }
        }

        let subject: Subject
        let id: String
        /// How the plugin wants it answered; its own word, to hand back.
        let via: String
        let questions: [Question]

    }

    struct Approval: Equatable, Sendable {
        let subject: Subject
        let detail: String?
    }

    /// What an agent put before the person, with things to decide, start or accept.
    struct Card: Equatable, Sendable {
        struct Item: Equatable, Sendable, Decodable, Identifiable {
            enum Kind: String, Sendable, Decodable { case question, next, loose }
            enum State: String, Sendable, Decodable { case open, answered, sent, done, handedBack }
            let id: String
            let kind: Kind
            let text: String
            var links: CardLinks?
            var options: [String]?
            var recommended: String?
            /// One per option: addresses, or files on the thread's machine.
            var images: [String]?
            /// What each of those is, as far as somebody said.
            var kinds: [Showing?]?
            /// How long each is that's a recording, as far as somebody said.
            var lengths: [Double?]?
            /// What a question is about.
            var contextImages: [Attention.Entry.ContextImage]?
            /// Where it can be done; anywhere if there are none.
            var devices: [Device]?
            let state: State
            var answer: String?
            /// The person put it off until then, in milliseconds since 1970.
            var laterUntil: Double?

            fileprivate var isPutOff: Bool {
                state == .open && laterUntil.map { Date(milliseconds: $0) > .now } ?? false
            }
        }

        let subject: Subject
        let summary: String
        var summaryLinks: CardLinks?
        let items: [Item]

        func items(_ kind: Item.Kind) -> [Item] { items.filter { $0.kind == kind } }

        var isOpen: Bool { items.contains { $0.state == .open } }

        /// What's still open, in words.
        var outline: String {
            let open = items.filter { $0.state == .open }
            func count(_ kind: Item.Kind) -> Int { open.count { $0.kind == kind } }
            return Word.parts(questions: count(.question), steps: count(.next), loose: count(.loose))
                .joined(separator: " · ")
        }
    }

    /// A turn that ended, with the last it said.
    struct Turn: Equatable, Sendable {
        let subject: Subject
        let excerpt: String
    }

    var failures: [Failure] = []
    var inquiries: [Inquiry] = []
    var approvals: [Approval] = []
    var cards: [Card] = []
    /// Turns that stopped in the middle of their work.
    var stalled: [Turn] = []
    var unread: [Turn] = []
    /// Threads whose turn had nothing for the person: their ids by title.
    var quiet: [Quiet] = []

    struct Quiet: Equatable, Sendable, Decodable {
        let threadId: String
        let title: String
    }

    var count: Int {
        failures.count + inquiries.count + approvals.count + cards.count + stalled.count
            + unread.count
    }

    func card(of threadID: String) -> Card? { cards.first { $0.subject.id == threadID } }
}

// MARK: - The plugin's answer

extension DecisionInbox: Decodable {
    private enum Key: CodingKey {
        case failed, questions, approvals, cards, stalled, unread, fyi
    }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: Key.self)
        func list<Element: Decodable>(_ key: Key) throws -> [Element] {
            try values.decodeIfPresent(KnownElements<Element>.self, forKey: key)?.elements ?? []
        }
        failures = try list(.failed)
        inquiries = try list(.questions)
        approvals = try list(.approvals)
        cards = try list(.cards)
        stalled = try list(.stalled)
        unread = try list(.unread)
        quiet = try list(.fyi)
    }
}

extension DecisionInbox.Subject: Decodable {
    private enum Key: CodingKey { case threadId, projectId, projectName, title, at }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: Key.self)
        id = try values.decode(String.self, forKey: .threadId)
        projectID = try values.decode(String.self, forKey: .projectId)
        projectName = try values.decodeIfPresent(String.self, forKey: .projectName)
        title = try values.decode(String.self, forKey: .title)
        date = Date(timeIntervalSince1970: try values.decode(Double.self, forKey: .at) / 1000)
    }
}

extension DecisionInbox.Failure: Decodable {
    private enum Key: CodingKey { case detail, archived, parentTitle }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: Key.self)
        subject = try .init(from: decoder)
        detail = try values.decodeIfPresent(String.self, forKey: .detail)
        isArchived = try values.decodeIfPresent(Bool.self, forKey: .archived) ?? false
        parentTitle = try values.decodeIfPresent(String.self, forKey: .parentTitle)
    }
}

extension DecisionInbox.Inquiry: Decodable {
    private enum Key: CodingKey { case interactionId, via, questions }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: Key.self)
        subject = try .init(from: decoder)
        id = try values.decode(String.self, forKey: .interactionId)
        via = try values.decode(String.self, forKey: .via)
        questions = try values.decode([Question].self, forKey: .questions)
    }
}

extension DecisionInbox.Approval: Decodable {
    private enum Key: CodingKey { case detail }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: Key.self)
        subject = try .init(from: decoder)
        detail = try values.decodeIfPresent(String.self, forKey: .detail)
    }
}

extension DecisionInbox.Card: Decodable {
    private enum Key: CodingKey { case summary, summaryLinks, items }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: Key.self)
        subject = try .init(from: decoder)
        summary = try values.decode(String.self, forKey: .summary)
        summaryLinks = try values.decodeIfPresent(CardLinks.self, forKey: .summaryLinks)
        items = try values.decode(KnownElements<Item>.self, forKey: .items).elements
            .filter { !$0.isPutOff }
    }
}

extension DecisionInbox.Card {
    /// The plugin's notes about a thread, its card among them.
    private struct Notes: Decodable {
        struct Card: Decodable {
            let postedAt: Double
            let summary: String
            let summaryLinks: CardLinks?
            let items: KnownElements<Item>
        }
        let decisionCard: Card?
    }

    /// The card as the plugin keeps it with the thread; nil if there is none.
    init?(notes: Data, of thread: ThreadReference, title: String) throws {
        guard let card = try JSONDecoder().decode(Notes.self, from: notes).decisionCard else {
            return nil
        }
        subject = .init(
            id: thread.threadID, projectID: thread.projectID ?? ThreadReference.personalProjectID,
            projectName: nil, title: title,
            date: Date(timeIntervalSince1970: card.postedAt / 1000))
        summary = card.summary
        summaryLinks = card.summaryLinks
        items = card.items.elements.filter { !$0.isPutOff }
    }
}

extension DecisionInbox.Turn: Decodable {
    private enum Key: CodingKey { case excerpt }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: Key.self)
        subject = try .init(from: decoder)
        excerpt = try values.decodeIfPresent(String.self, forKey: .excerpt) ?? ""
    }
}
