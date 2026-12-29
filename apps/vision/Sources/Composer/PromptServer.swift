import Foundation

/// What the message boxes of a window ask its server. Some of that stays true for
/// a while, so that one thread's box has it from another's.
@MainActor
final class PromptServer {
    /// What bb's settings say about sending.
    struct Settings: Decodable, Sendable {
        struct General: Decodable, Sendable {
            let steerActiveThreadOnEnter, allowFastServiceTier: Bool?
        }
        let generalSettings: General?
        let primaryHostId: String?

        /// Whether a message goes into what the agent does, unless asked otherwise.
        var steers: Bool { generalSettings?.steerActiveThreadOnEnter ?? true }
        var allowsTiers: Bool { generalSettings?.allowFastServiceTier ?? true }
    }

    let session: ServerSession
    private var known: [String: (text: String, time: ContinuousClock.Instant)] = [:]
    private var lessons: [String: Lesson] = [:]

    init(session: ServerSession) { self.session = session }

    var id: String { session.profile.id }

    /// `age` is how old the answer may be.
    func text(
        _ path: String, _ query: [String: String?] = [:], age: Duration = .zero
    ) async throws -> String {
        let items = query.compactMapValues(\.self).sorted { $0.key < $1.key }
            .map { URLQueryItem(name: $0.key, value: $0.value) }
        let key = path + items.map { "&\($0.name)=\($0.value ?? "")" }.joined()
        if let known = known[key], known.time + age > .now { return known.text }
        let data = try await ThreadBoard.send(.init(method: "GET", path: path, query: items), session)
        let text = String(decoding: data, as: UTF8.self)
        if age > .zero { known[key] = (text, .now) }
        return text
    }

    /// Nil if it can't be had, for what a box can do without.
    func perhaps(
        _ path: String, _ query: [String: String?] = [:], age: Duration = .zero
    ) async -> String? {
        try? await text(path, query, age: age)
    }

    func settings() async -> Settings? {
        guard let text = await perhaps("system/config", age: .seconds(60)) else { return nil }
        return try? JSONDecoder().decode(Settings.self, from: Data(text.utf8))
    }

    // MARK: - What there is to mention

    /// Something bb's code learns from the server, and goes on learning after whoever
    /// asked for it doesn't wait any more.
    private struct Lesson {
        let task: Task<Bool, Never>
        let time = ContinuousClock.now
        /// Whether an earlier one can do meanwhile.
        let isKnown: Bool
    }

    /// Has bb's code know the threads and projects there are to mention.
    func learnThreads(with engine: TimelineEngine) async {
        await learn(for: .seconds(30), from: "sidebar-bootstrap") { [id] text in
            try await engine.learnThreads(of: id, text)
        }
    }

    /// The same for archived threads, which are many and seldom change.
    func learnArchived(with engine: TimelineEngine) async {
        await learn(for: .seconds(600), from: "threads", ["archived": "true"]) { [id] text in
            try await engine.learnArchived(of: id, text)
        }
    }

    private func learn(
        for age: Duration, from path: String, _ query: [String: String?] = [:],
        by teach: @escaping @Sendable (String) async throws -> Void
    ) async {
        var lesson = lessons[path]
        if lesson.map({ $0.time + age <= .now }) ?? true {
            let last = lesson
            let task = Task {
                guard let text = await perhaps(path, query) else { return false }
                return (try? await teach(text)) != nil
            }
            lesson = Lesson(task: task, isKnown: last != nil)
            lessons[path] = lesson
        }
        guard let lesson, !lesson.isKnown else { return }
        if await !lesson.task.value { lessons[path] = nil }
    }

    @discardableResult
    func post(_ path: String, _ body: String) async throws -> Data {
        try await ThreadBoard.send(
            .init(method: "POST", path: path, body: Data(body.utf8)), session)
    }

    // MARK: - Coordinators, which need the Decisions plugin

    /// Nil also without the plugin, or from an older version of it.
    func coordinatorSetup(of project: String) async -> CoordinatorSetup? {
        guard project != ThreadReference.personalProjectID else { return nil }
        let request = ThreadBoard.rpc("coordinatorSetup", ["projectId": project])
        guard let data = try? await ThreadBoard.send(request, session) else { return nil }
        return try? PluginAnswer.result(CoordinatorSetup.self, data)
    }

    /// Has a thread look after its project from now on. Answers what went wrong.
    func startCoordinator(_ threadID: String) async -> String? {
        struct Started: Decodable {
            let hasCheck: Bool
            let reason: String?
        }
        do {
            let request = ThreadBoard.rpc("startCoordinator", ["threadId": threadID])
            let started = try PluginAnswer.result(
                Started.self, try await ThreadBoard.send(request, session))
            return started.hasCheck ? nil : started.reason ?? "It has no hourly check."
        } catch {
            return "It’s no coordinator yet: \(error.localizedDescription)"
        }
    }

    // MARK: - Issues, which need the Decisions plugin too

    /// Nil also without the plugin, or from an older version of it.
    func issues(of project: String) async -> ProjectIssues? {
        guard project != ThreadReference.personalProjectID else { return nil }
        let request = ThreadBoard.rpc("listIssues", ["projectId": project])
        guard let data = try? await ThreadBoard.send(request, session) else { return nil }
        return try? PluginAnswer.result(ProjectIssues.self, data)
    }

    // MARK: - Files

    func content(of attachment: MessageDraft.Attachment, in project: String?) async -> Data? {
        guard let project = attachment.projectID ?? project else { return nil }
        return try? await ThreadBoard.send(
            .init(
                method: "GET", path: "projects/\(project)/attachments/content",
                query: [.init(name: "path", value: attachment.path)]), session)
    }

    /// Has the server keep a file. `progress` hears how much of it is there.
    func upload(
        _ file: MessageFile, to project: String,
        progress: @escaping @MainActor @Sendable (Double) -> Void
    ) async throws -> MessageDraft.Attachment {
        await session.prepare()
        let boundary = "bb-\(UUID().uuidString)"
        var request = URLRequest(
            url: session.profile.serverURL.appending(path: "api/v1/projects/\(project)/attachments"))
        request.httpMethod = "POST"
        request.httpShouldHandleCookies = false
        request.timeoutInterval = 120
        request.setValue(
            "multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "content-type")
        if let cookies = await session.cookieHeader() {
            request.setValue(cookies, forHTTPHeaderField: "cookie")
        }
        let (data, response) = try await URLSession.shared.upload(
            for: request, from: file.form(boundary), delegate: UploadWatcher(progress: progress))
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status),
            let attachment = MessageDraft.Attachment(data, project: project)
        else {
            struct Answer: Decodable { let message: String? }
            throw ThreadBoard.RequestFailure(
                status: status,
                detail: (try? JSONDecoder().decode(Answer.self, from: data))?.message)
        }
        return attachment
    }
}

private final class UploadWatcher: NSObject, URLSessionTaskDelegate {
    private let progress: @MainActor @Sendable (Double) -> Void

    init(progress: @escaping @MainActor @Sendable (Double) -> Void) { self.progress = progress }

    func urlSession(
        _ session: URLSession, task: URLSessionTask, didSendBodyData bytesSent: Int64,
        totalBytesSent: Int64, totalBytesExpectedToSend: Int64
    ) {
        guard totalBytesExpectedToSend > 0 else { return }
        let share = Double(totalBytesSent) / Double(totalBytesExpectedToSend)
        let progress = progress
        Task { @MainActor in progress(share) }
    }
}

extension MessageFile {
    /// The body of a form with it as the only field.
    func form(_ boundary: String) -> Data {
        // What would end the name, or its line.
        let name = name.replacing("\"", with: "%22").replacing("\r", with: " ")
            .replacing("\n", with: " ")
        var body = Data()
        body.append(
            Data(
                ("--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"\(name)\"\r\n"
                    + "Content-Type: \(type)\r\n\r\n").utf8))
        body.append(data)
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))
        return body
    }
}
