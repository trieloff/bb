import Foundation

/// Something the person does about an entry of the inbox: a call to the plugin.
struct DecisionCall: Equatable, Sendable {
    enum CardAction: Equatable, Sendable {
        case answer(String)
        case run, notNow, handBack, done, reopen
        /// Ends the wait of what was put off.
        case now

        fileprivate var name: String {
            switch self {
            case .answer: "answer"
            case .run: "run"
            case .notNow: "notNow"
            case .handBack: "handBack"
            case .done: "done"
            case .reopen: "reopen"
            case .now: "now"
            }
        }

        fileprivate var outcome: DecisionInbox.Card.Item.State? {
            switch self {
            case .done: .done
            case .reopen: .open
            case .handBack: .handedBack
            case .answer, .run, .notNow, .now: nil
            }
        }
    }

    let method: String
    let threadID: String
    /// The part of the entry it is about, which shows that it's under way.
    let part: String
    let body: Data?
    /// How a loose end stands after it. Nil for all else.
    private(set) var outcome: DecisionInbox.Card.Item.State?

    /// Whether a list to tick off can show it as done right away.
    var isTick: Bool { outcome != nil }

    private init(_ method: String, _ threadID: String, part: String? = nil, _ input: some Encodable) {
        self.method = method
        self.threadID = threadID
        self.part = part ?? method
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        body = try? encoder.encode(input)
    }

    private init(_ method: String, _ threadID: String) {
        self.init(method, threadID, ["threadId": threadID])
    }

    static func act(
        _ action: CardAction, on item: DecisionInbox.Card.Item, of threadID: String
    ) -> Self {
        struct Input: Encodable {
            let threadId, itemId, action: String
            var answer: String?
        }
        var input = Input(threadId: threadID, itemId: item.id, action: action.name)
        if case .answer(let answer) = action { input.answer = answer }
        var call = Self("actOnCard", threadID, part: item.id, input)
        if item.kind == .loose { call.outcome = action.outcome }
        return call
    }

    static func answer(
        _ inquiry: DecisionInbox.Inquiry, with answers: [String: DecisionInbox.Inquiry.Answer]
    ) -> Self {
        struct Input: Encodable {
            let threadId, interactionId, via: String
            let answers: [String: DecisionInbox.Inquiry.Answer]
        }
        return Self(
            "answerInteraction", inquiry.subject.id, part: inquiry.id,
            Input(
                threadId: inquiry.subject.id, interactionId: inquiry.id, via: inquiry.via,
                answers: answers))
    }

    static func clearCard(of threadID: String) -> Self { Self("clearCard", threadID) }
    static func retry(_ threadID: String) -> Self { Self("retryThread", threadID) }
    static func dismissFailure(of threadID: String) -> Self { Self("dismissFailure", threadID) }
    static func resume(_ threadID: String) -> Self { Self("continueThread", threadID) }

    var request: ThreadBoard.Request {
        .init(method: "POST", path: "\(DecisionsAnswer.plugin)/\(method)", body: body)
    }
}

extension DecisionsAnswer {
    static func inbox(_ data: Data) throws -> DecisionInbox {
        try PluginAnswer.result(DecisionInbox.self, data)
    }

    /// Why the plugin didn't do what it was asked, which it answers as a success.
    static func refusal(_ data: Data) -> String? {
        struct Answer: Decodable {
            let ok: Bool?
            let reason: String?
        }
        guard let answer = try? PluginAnswer.result(Answer.self, data), answer.ok == false else { return nil }
        return answer.reason ?? "The server refused it."
    }
}
