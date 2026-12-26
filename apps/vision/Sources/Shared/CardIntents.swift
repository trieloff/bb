import AppIntents

/// Gives an answer from a button outside the app. The server holds it for a few
/// seconds, in which `TakeBack` drops it.
struct GiveAnswer: AppIntent {
    static let title: LocalizedStringResource = "Answer"
    static let isDiscoverable = false

    @Parameter(title: "Entry") var entryID: String
    @Parameter(title: "Action") var action: String
    @Parameter(title: "Values") var values: [String]
    @Parameter(title: "Text") var text: String?

    init() {}

    init(_ answer: AttentionAnswer) {
        entryID = answer.entryID
        action = answer.action.rawValue
        values = answer.values
        text = answer.text
    }

    func perform() async throws -> some IntentResult {
        _ = try await send()
        return .result()
    }

    func send() async throws -> AttentionReceipt {
        guard let action = AttentionAnswer.Action(rawValue: action) else {
            return AttentionReceipt(ok: false)
        }
        return try await ServerLink.current().answer(
            .init(entryID: entryID, action: action, values: values, text: text))
    }
}

struct TakeBack: AppIntent {
    static let title: LocalizedStringResource = "Undo"
    static let isDiscoverable = false

    @Parameter(title: "Answer") var answerID: String

    init() {}

    init(_ answerID: String) { self.answerID = answerID }

    func perform() async throws -> some IntentResult {
        _ = try await send()
        return .result()
    }

    func send() async throws -> AttentionReceipt {
        try await ServerLink.current().takeBack(answerID)
    }
}
