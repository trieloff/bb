import Foundation

/// Something the person does about an entry of the inbox: a call to the plugin.
struct DecisionCall: Equatable, Sendable {
    enum CardAction: Equatable, Sendable {
        case answer(String)
        case run, handBack, done, reopen

        fileprivate var name: String {
            switch self {
            case .answer: "answer"
            case .run: "run"
            case .handBack: "handBack"
            case .done: "done"
            case .reopen: "reopen"
            }
        }
    }

    let method: String
    let threadID: String
    /// The part of the entry it is about, which shows that it's under way.
    let part: String
    let body: Data?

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
        return Self("actOnCard", threadID, part: item.id, input)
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

    static func markRead(_ threadIDs: [String]) -> Self {
        // No more at once than the plugin takes.
        Self("markThreadsRead", threadIDs.first ?? "", ["threadIds": Array(threadIDs.prefix(200))])
    }

    /// For as long as the plugin thinks right: until tomorrow, then longer.
    static func snooze(_ subject: DecisionInbox.Subject) -> Self {
        Self(
            "quickSnooze", subject.id, ["threadId": subject.id, "projectId": subject.projectID])
    }

    var request: ThreadBoard.Request {
        .init(method: "POST", path: "\(DecisionsAnswer.plugin)/\(method)", body: body)
    }
}

extension DecisionsAnswer {
    static func inbox(_ data: Data) throws -> DecisionInbox {
        struct Envelope: Decodable { let result: DecisionInbox }
        return try JSONDecoder().decode(Envelope.self, from: data).result
    }

    /// Why the plugin didn't do what it was asked, which it answers as a success.
    static func refusal(_ data: Data) -> String? {
        struct Envelope: Decodable {
            struct Result: Decodable {
                let ok: Bool?
                let reason: String?
            }
            let result: Result
        }
        guard let result = try? JSONDecoder().decode(Envelope.self, from: data).result,
            result.ok == false
        else { return nil }
        return result.reason ?? "The server didn't accept that."
    }
}
