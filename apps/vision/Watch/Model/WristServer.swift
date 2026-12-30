import Foundation

/// What the watch asks of a server. Answers come as the server gave them, so that
/// they can be kept.
protocol WristServer: AnyObject, Sendable {
    func queue() async throws -> Data
    func coordinatorList() async throws -> Data
    func workList() async throws -> Data
    func cover(of threadID: String) async throws -> Data
    /// A thread's, by its hash.
    func picture(_ hash: String) async throws -> Data
    func answer(_ answer: AttentionAnswer) async throws -> AttentionReceipt
    func takeBack(_ answerID: String) async throws -> AttentionReceipt
    /// Has the server send a message at that time, whatever becomes of the watch.
    /// Returns what it's called while it waits; nil if it's out already.
    func say(_ words: String, to threadID: String, at time: Date) async throws -> String?
    func unsay(_ messageID: String, to threadID: String) async throws
    /// What was said in a recording.
    func writeDown(_ sound: Data) async throws -> String
}

extension ServerLink: WristServer {
    func queue() async throws -> Data { try await call("listQueue", [String: String]()) }

    func coordinatorList() async throws -> Data {
        try await call("listCoordinators", [String: String]())
    }

    func workList() async throws -> Data { try await call("listWork", [String: String]()) }

    func cover(of threadID: String) async throws -> Data {
        try await call("listCovers", ["threadIds": [threadID]])
    }

    func say(_ words: String, to threadID: String, at time: Date) async throws -> String? {
        struct Message: Encodable {
            struct Part: Encodable {
                var type = "text"
                let text: String
                var mentions: [String] = []
            }
            let input: [Part]
            // One at work gets it once it's done.
            var mode = "queue-if-active"
            let sendAt: Int
        }
        struct Answer: Decodable {
            struct Queued: Decodable { let id: String }
            let queuedMessage: Queued?
        }
        let message = Message(
            input: [.init(text: words)], sendAt: Int(time.timeIntervalSince1970 * 1000))
        let data = try await send(
            "POST", "threads/\(threadID)/send", try JSONEncoder().encode(message))
        return try JSONDecoder().decode(Answer.self, from: data).queuedMessage?.id
    }

    func writeDown(_ sound: Data) async throws -> String {
        let form = VoiceForm(sound)
        let data = try await send(
            "POST", VoiceForm.path, form.body, type: form.type, patience: 60, canRepeat: true)
        return try JSONDecoder().decode(VoiceForm.Answer.self, from: data).text
    }

    func unsay(_ messageID: String, to threadID: String) async throws {
        _ = try await send("DELETE", "threads/\(threadID)/queued-messages/\(messageID)")
    }
}
