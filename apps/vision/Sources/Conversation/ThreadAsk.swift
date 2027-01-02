import Foundation

/// What an agent stopped for, as packages/vision-timeline describes it.
enum ThreadAsk: Identifiable, Equatable, Sendable {
    /// One way to answer.
    struct Choice: Decodable, Equatable, Identifiable, Sendable {
        enum Decision: String, Decodable, Sendable {
            case once = "allow_once"
            case always = "allow_for_session"
            case deny
        }
        let decision: Decision
        /// What the server wants to hear, as JSON.
        let resolution: String

        var id: String { decision.rawValue }

        private enum CodingKeys: String, CodingKey {
            case decision = "id"
            case resolution
        }

        /// As in the Inbox.
        func words(forPlan isPlan: Bool) -> AnswerWords {
            switch decision {
            case .once: isPlan ? .startPlan : .allowOnce
            case .always: isPlan ? .startPlan : .allowAlways
            case .deny: isPlan ? .changePlan : .deny
            }
        }
    }

    struct Inquiry: Decodable, Equatable, Sendable {
        let id: String
        let isAnswered: Bool
        let questions: [DecisionInbox.Inquiry.Question]
        /// Whether a plugin asks, which also goes on without an answer.
        var isDeclinable = false

        private enum CodingKeys: CodingKey { case id, isAnswered, questions }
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

    /// Its plan as the Inbox has one, to say there what should change.
    static func entry(for plan: Plan, in thread: ThreadReference, called name: String) -> Attention.Entry {
        var entry = Attention.Entry(
            id: "ask/\(plan.id)", kind: .plan, threadID: thread.threadID, projectID: thread.projectID ?? "",
            title: name, since: .now, text: plan.title)
        entry.detail = plan.plan
        entry.options = plan.choices.map { choice in
            .init(value: choice.decision == .deny ? "deny" : "allow", label: choice.words(forPlan: true).title)
        }
        return entry
    }

    /// Passwords, keys and the like, which go to a file rather than the agent.
    struct Secrets: Decodable, Equatable, Identifiable, Sendable {
        struct Field: Decodable, Equatable, Identifiable, Sendable {
            let name: String
            let description: String?
            var id: String { name }
        }
        struct Destination: Decodable, Equatable, Sendable {
            enum Kind: String, Decodable, Sendable { case dotenv }
            let kind: Kind
            let path: String
            let machine: String?
        }
        struct Form: Decodable, Equatable, Sendable {
            let purpose: String?
            let destination: Destination
            let fields: [Field]
        }
        let id: String
        let isAnswered: Bool
        let form: Form

        private static let longest = 16 * 1024

        /// Whether a file of this kind can hold it, by the rules of the plugin
        /// that writes it.
        static func canKeep(_ value: String) -> Bool {
            guard !value.isEmpty, value.utf16.count <= longest,
                !value.unicodeScalars.contains(where: { "\n\r\0".unicodeScalars.contains($0) })
            else { return false }
            if !value.contains("'") { return true }
            if !value.contains("\""), !value.contains("\\n"), !value.contains("\\r") { return true }
            return !value.contains("#")
                && value == value.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        /// What the server takes for the values, by the names of their fields.
        static func response(_ values: [String: String]) -> Data? {
            let encoder = JSONEncoder()
            encoder.outputFormatting = .sortedKeys
            return try? encoder.encode(["value": ["values": values]])
        }
    }

    case questions(Inquiry)
    case approval(Approval)
    case plan(Plan)
    case secrets(Secrets)
    /// A plugin asks, with a view of its own in the page.
    case page(id: String)

    var id: String {
        switch self {
        case .questions(let ask): ask.id
        case .approval(let ask): ask.id
        case .plan(let ask): ask.id
        case .secrets(let ask): ask.id
        case .page(let id): id
        }
    }

    /// Whether the answer is on its way to the agent.
    var isAnswered: Bool {
        switch self {
        case .questions(let ask): ask.isAnswered
        case .approval(let ask): ask.isAnswered
        case .plan(let ask): ask.isAnswered
        case .secrets(let ask): ask.isAnswered
        case .page: false
        }
    }

    var isForPage: Bool { if case .page = self { true } else { false } }

    /// Whether it goes on without an answer.
    var isDeclinable: Bool {
        switch self {
        case .questions(let ask): ask.isDeclinable
        case .secrets: true
        case .approval, .plan, .page: false
        }
    }

    /// What the server takes for answers to questions, or the plugin that asks them.
    /// Those without one are left out.
    static func resolution(
        _ answers: [String: DecisionInbox.Inquiry.Answer], forPlugin isForPlugin: Bool = false
    ) -> Data? {
        struct Resolution: Encodable {
            let kind = "user_answer"
            let answers: [String: DecisionInbox.Inquiry.Answer]
        }
        let given = answers.filter { !$0.value.isEmpty }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return isForPlugin
            ? try? encoder.encode(["value": ["answers": given]])
            : try? encoder.encode(Resolution(answers: given))
    }
}

extension ThreadAsk: Decodable {
    private enum Key: CodingKey { case kind, id, isAnswered, form }
    private enum Kind: String, Decodable { case questions, asked, askedByCodex, approval, plan, secrets, page }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: Key.self)
        self =
            switch try values.decode(Kind.self, forKey: .kind) {
            case .questions: .questions(try Inquiry(from: decoder))
            case .asked: try Self.asked(Asked.self, from: decoder)
            case .askedByCodex: try Self.asked(AskedByCodex.self, from: decoder)
            case .approval: .approval(try Approval(from: decoder))
            case .plan: .plan(try Plan(from: decoder))
            case .secrets: try Self.secrets(from: decoder)
            case .page: .page(id: try values.decode(String.self, forKey: .id))
            }
    }

    /// The form is the plugin's own. One the app doesn't know stays in the page.
    private static func secrets(from decoder: any Decoder) throws -> ThreadAsk {
        if let ask = try? Secrets(from: decoder), !ask.form.fields.isEmpty { return .secrets(ask) }
        let values = try decoder.container(keyedBy: Key.self)
        return .page(id: try values.decode(String.self, forKey: .id))
    }

    /// The same for questions.
    private static func asked<Form: AskingForm>(_: Form.Type, from decoder: any Decoder) throws -> ThreadAsk {
        let values = try decoder.container(keyedBy: Key.self)
        let id = try values.decode(String.self, forKey: .id)
        guard let questions = try? values.decode(Form.self, forKey: .form).inquired, !questions.isEmpty else {
            return .page(id: id)
        }
        let isAnswered = try values.decode(Bool.self, forKey: .isAnswered)
        return .questions(.init(id: id, isAnswered: isAnswered, questions: questions, isDeclinable: true))
    }
}

/// How a plugin writes down what it asks.
private protocol AskingForm: Decodable {
    var inquired: [DecisionInbox.Inquiry.Question] { get }
}

/// By bb's plugin for agents that have no questions of their own. Options with something to look at
/// stay in the page, which shows that.
private struct Asked: AskingForm {
    let questions: [DecisionInbox.Inquiry.Question]
    var inquired: [DecisionInbox.Inquiry.Question] { questions }

    private enum Key: CodingKey { case questions }
    private struct Looks: Decodable {
        struct Option: Decodable { let preview: String? }
        let options: [Option]
    }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: Key.self)
        let hasLooks = try values.decode([Looks].self, forKey: .questions)
            .contains { $0.options.contains { $0.preview != nil } }
        questions = hasLooks ? [] : try values.decode([DecisionInbox.Inquiry.Question].self, forKey: .questions)
    }
}

/// By Codex, which goes on meanwhile. The names of questions and options are what its plugin makes
/// of their places.
private struct AskedByCodex: AskingForm {
    struct Question: Decodable {
        let title: String
        let options: [String]?
    }
    let questions: [Question]

    var inquired: [DecisionInbox.Inquiry.Question] {
        questions.enumerated().map { place, question in
            .init(
                id: "question-\(place + 1)", prompt: question.title, multiSelect: false, allowFreeText: true,
                options: (question.options ?? []).enumerated().map { place, label in
                    .init(value: "option-\(place + 1)", label: label, description: nil)
                })
        }
    }
}

/// A message that is still to be sent, or something bb does by itself later.
struct QueuedMessage: Decodable, Equatable, Identifiable, Sendable {
    enum Reason: String, Decodable, Sendable {
        case busy, starting, time, machine, person, held, problem

        var symbol: String {
            switch self {
            case .busy: "arrow.turn.down.right"
            case .starting: "hourglass"
            case .time: "clock"
            case .machine: "desktopcomputer"
            case .person: "questionmark.circle"
            case .held: "pause.circle"
            case .problem: "exclamationmark.triangle.fill"
            }
        }
    }

    let id: String
    let reason: Reason
    /// Whether it goes in one message with the one after it.
    let isWithNext: Bool
    let updatedAt: Double
    let title: String
    /// What the person can edit; nil if there's nothing.
    let text: String?
    /// What it waits for, with `{time}` where `sendAt` goes.
    /// Nil if it only waits for its turn.
    private let wait: String?
    /// What holds it up, though its thread could go on; nil if nothing does.
    let cause: String?
    private let sendAt: Double?
    let isBad: Bool
    /// Whether the person wrote it.
    let isOwn: Bool
    /// What it will be once it's sent, if another agent, bb or an automation wrote it.
    let notice: Notice?
    let attachments: Int
    let canSend: Bool
    let canReschedule: Bool

    var date: Date? { sendAt.map { Date(milliseconds: $0) } }

    /// Whether it goes as soon as it can, and says something.
    var isInConversation: Bool { !isBad && sendAt == nil && (isOwn || notice != nil) }

    func caption(now: Date = .now, calendar: Calendar = .current) -> String? {
        guard let date else { return wait }
        return wait?.replacing("{time}", with: date.when(from: now, in: .sentence, calendar: calendar)).capitalizedFirst
    }
}
