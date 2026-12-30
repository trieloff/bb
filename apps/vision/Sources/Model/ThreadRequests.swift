import Foundation

/// What the board asks the server for.
extension ThreadBoard {
    /// What a thread's menu does on the server.
    enum Action: Equatable, Sendable {
        case markRead, markUnread, pin, unpin, regenerateTitle, archive, unarchive
        case rename(String)
        /// A pinned one, right behind one and right before another.
        case place(after: String?, before: String?)
        /// Under another thread, or under none.
        case move(under: String?)
        case send(String)
        case delete
        // The rest needs the Decisions plugin.
        case snooze(until: Date)
        /// The plugin wakes the thread when something happens to the pull request.
        case quickSnooze(projectID: String, pullRequest: URL?)
        case wake
        case setCoordinator(Bool)

        /// Whether the plugin has to be asked where the thread belongs now.
        var movesThread: Bool {
            switch self {
            case .markRead, .markUnread, .pin, .unpin, .place, .regenerateTitle, .rename, .send: false
            case .move, .archive, .unarchive, .delete, .snooze, .quickSnooze, .wake, .setCoordinator: true
            }
        }
    }

    nonisolated static func archivedIDs(_ data: Data) -> [String]? {
        struct Answer: Decodable { let archivedThreadIds: [String] }
        return try? JSONDecoder().decode(Answer.self, from: data).archivedThreadIds
    }

    struct Request: Equatable, Sendable {
        let method: String
        let path: String
        var query: [URLQueryItem] = []
        var body: Data?
        var bodyType = "application/json"
        /// Which part of a file it's for, as HTTP has it.
        var range: String?
    }

    private struct Message: Encodable {
        struct Part: Encodable {
            var type = "text"
            let text: String
            var mentions: [String] = []
        }
        let input: [Part]
        let mode: String
    }

    private struct SnoozeInput: Encodable {
        let threadId: String
        let snoozedUntil: Int
    }

    private struct QuickSnoozeInput: Encodable {
        let threadId, projectId: String
        let pullRequestUrl: URL?
    }

    /// A call to the Decisions plugin.
    nonisolated static func rpc(
        _ method: String, _ input: some Encodable = [String: String]()
    ) -> Request {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return Request(
            method: "POST", path: "\(DecisionsAnswer.plugin)/\(method)",
            body: try? encoder.encode(input))
    }

    nonisolated static func request(_ action: Action, threadID: String) -> Request {
        let thread = "threads/\(threadID)"
        return switch action {
        case .markRead: Request(method: "POST", path: "\(thread)/read")
        case .markUnread: Request(method: "POST", path: "\(thread)/unread")
        case .pin: Request(method: "POST", path: "\(thread)/pin")
        case .unpin: Request(method: "POST", path: "\(thread)/unpin")
        case .place(let previous, let next):
            Request(
                method: "PATCH", path: "\(thread)/pin-order",
                body: try? JSONEncoder().encode(["previousThreadId": previous, "nextThreadId": next]))
        case .regenerateTitle: Request(method: "POST", path: "\(thread)/title/regenerate")
        case .archive: Request(method: "POST", path: "\(thread)/archive-all")
        case .unarchive: Request(method: "POST", path: "\(thread)/unarchive")
        case .rename(let title):
            Request(method: "PATCH", path: thread, body: try? JSONEncoder().encode(["title": title]))
        case .move(let parentID):
            Request(
                method: "PATCH", path: thread,
                body: try? JSONEncoder().encode(["parentThreadId": parentID]))
        case .send(let text):
            // One at work gets it once it's done.
            Request(
                method: "POST", path: "\(thread)/send",
                body: try? JSONEncoder().encode(
                    Message(input: [.init(text: text)], mode: "queue-if-active")))
        case .delete:
            // The person confirmed the children too: the dialog counted them.
            Request(
                method: "DELETE", path: thread,
                body: try? JSONEncoder().encode(["childThreadsConfirmed": true]))
        case .snooze(let until):
            rpc("snooze", SnoozeInput(threadId: threadID, snoozedUntil: until.milliseconds))
        case .quickSnooze(let projectID, let pullRequest):
            rpc(
                "quickSnooze",
                QuickSnoozeInput(
                    threadId: threadID, projectId: projectID, pullRequestUrl: pullRequest))
        case .wake: rpc("unsnooze", ["threadId": threadID])
        case .setCoordinator(let isOne):
            rpc("setCoordinator", ["threadId": threadID, "value": isOne ? "on" : "off"])
        }
    }

    struct RequestFailure: Error, LocalizedError {
        let status: Int
        var detail: String?
        /// Whether the server has no such thing; bb's demo server says so with a
        /// status of its own.
        var isMissing: Bool { status == 404 || status == 501 }
        var errorDescription: String? {
            switch status {
            case 401: "Sign in on the page first."
            case 503: detail ?? "Can't reach bb."
            default: detail ?? "Server error \(status)."
            }
        }

        init(status: Int, detail: String? = nil) {
            self.status = status
            self.detail = detail
        }

        /// bb says what's wrong at the top of its answer, a plugin one level down.
        init(status: Int, answer: Data) {
            struct Reason: Decodable { let message: String? }
            struct Wrapped: Decodable { let error: Reason }
            let decoder = JSONDecoder()
            let reason = try? decoder.decode(Reason.self, from: answer).message
            let wrapped = try? decoder.decode(Wrapped.self, from: answer).error.message
            self.init(status: status, detail: reason ?? wrapped)
        }
    }

    static func fetch(_ session: ServerSession) async throws -> SidebarBootstrap {
        let data = try await send(Request(method: "GET", path: "sidebar-bootstrap"), session)
        return try await Task.detached { try JSONDecoder().decode(SidebarBootstrap.self, from: data) }
            .value
    }

    static func send(_ call: Request, _ session: ServerSession) async throws -> Data {
        try await answer(to: call, session).data
    }

    /// The same with what the server says of it.
    static func answer(
        to call: Request, _ session: ServerSession
    ) async throws -> (data: Data, response: HTTPURLResponse?) {
        let request = await urlRequest(for: call, session)
        var (data, response) = try await URLSession.shared.data(for: request)
        // bb connect and bb answer so before anything happens: while the tunnel
        // comes back, or a plugin starts again.
        for pause in [Duration.seconds(1), .seconds(3)] {
            guard (response as? HTTPURLResponse)?.statusCode == 503 else { break }
            try await Task.sleep(for: pause)
            (data, response) = try await URLSession.shared.data(for: request)
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            throw RequestFailure(status: status, answer: data)
        }
        return (data, response as? HTTPURLResponse)
    }

    static func urlRequest(for call: Request, _ session: ServerSession) async -> URLRequest {
        await session.prepare()
        let url = session.profile.serverURL.appending(path: "api/v1/\(call.path)")
        var request = URLRequest(url: call.query.isEmpty ? url : url.appending(queryItems: call.query))
        request.httpMethod = call.method
        request.httpBody = call.body
        request.httpShouldHandleCookies = false
        request.timeoutInterval = 20
        if call.method != "GET" {
            request.setValue(call.bodyType, forHTTPHeaderField: "content-type")
        }
        if let range = call.range { request.setValue(range, forHTTPHeaderField: "range") }
        if let cookies = await session.cookieHeader() {
            request.setValue(cookies, forHTTPHeaderField: "cookie")
        }
        return request
    }
}
