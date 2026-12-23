import Foundation

/// What an agent stopped for, as packages/vision-timeline describes it.
enum ThreadAsk: Identifiable, Equatable, Sendable {
    /// One way to answer.
    struct Choice: Decodable, Equatable, Identifiable, Sendable {
        enum Role: String, Decodable, Sendable { case main, other, deny }
        let id, title: String
        let role: Role
        /// What the server wants to hear, as JSON.
        let resolution: String
    }

    struct Inquiry: Decodable, Equatable, Sendable {
        let id: String
        let isAnswered: Bool
        let questions: [DecisionInbox.Inquiry.Question]
    }

    /// Something the agent wants to do.
    struct Approval: Decodable, Equatable, Sendable {
        let id: String
        let isAnswered: Bool
        let title: String
        let command: String?
        let headline: String?
        let details: [String]
        let text: String?
        let choices: [Choice]
    }

    struct Plan: Decodable, Equatable, Sendable {
        let id: String
        let isAnswered: Bool
        let title: String
        let plan: String
        let path: String?
        let choices: [Choice]
    }

    case questions(Inquiry)
    case approval(Approval)
    case plan(Plan)
    /// A plugin asks, with a view of its own in the page.
    case page(id: String)

    var id: String {
        switch self {
        case .questions(let ask): ask.id
        case .approval(let ask): ask.id
        case .plan(let ask): ask.id
        case .page(let id): id
        }
    }

    /// Whether the answer is on its way to the agent.
    var isAnswered: Bool {
        switch self {
        case .questions(let ask): ask.isAnswered
        case .approval(let ask): ask.isAnswered
        case .plan(let ask): ask.isAnswered
        case .page: false
        }
    }

    var isForPage: Bool { if case .page = self { true } else { false } }

    /// What the server takes for answers to questions. Those without one are
    /// left out.
    static func resolution(_ answers: [String: DecisionInbox.Inquiry.Answer]) -> Data? {
        struct Resolution: Encodable {
            let kind = "user_answer"
            let answers: [String: DecisionInbox.Inquiry.Answer]
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return try? encoder.encode(Resolution(answers: answers.filter { !$0.value.isEmpty }))
    }
}

extension ThreadAsk: Decodable {
    private enum Key: CodingKey { case kind, id }
    private enum Kind: String, Decodable { case questions, approval, plan, page }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: Key.self)
        self =
            switch try values.decode(Kind.self, forKey: .kind) {
            case .questions: .questions(try Inquiry(from: decoder))
            case .approval: .approval(try Approval(from: decoder))
            case .plan: .plan(try Plan(from: decoder))
            case .page: .page(id: try values.decode(String.self, forKey: .id))
            }
    }
}

/// A message that is still to be sent, or something bb does by itself later.
struct QueuedMessage: Decodable, Equatable, Identifiable, Sendable {
    let id: String
    let updatedAt: Double
    let title: String
    /// What the person can edit; nil if there's nothing.
    let text: String?
    /// What it waits for, with `{time}` where `sendAt` goes.
    private let wait: String?
    private let sendAt: Double?
    let isBad: Bool
    /// Whether the person wrote it.
    let isOwn: Bool
    let senderThreadId: String?
    let attachments: Int
    let canSend: Bool
    let canReschedule: Bool

    var date: Date? { sendAt.map { Date(milliseconds: $0) } }

    func caption(now: Date = .now, calendar: Calendar = .current) -> String? {
        guard let wait else { return nil }
        guard let date else { return wait }
        let isToday = calendar.isDate(date, inSameDayAs: now)
        let time = date.formatted(date: isToday ? .omitted : .abbreviated, time: .shortened)
        return wait.replacing("{time}", with: time)
    }
}
