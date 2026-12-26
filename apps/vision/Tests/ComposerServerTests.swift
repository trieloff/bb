import Foundation
import Testing

@testable import BBVision

/// Plays the part of the server that the message box asks.
private final class PromptStub: URLProtocol, @unchecked Sendable {
    static let host = "prompt.example.test"
    nonisolated(unsafe) static var answers: [String: String] = [:]
    nonisolated(unsafe) static var requests: [(what: String, body: Data)] = []

    override class func canInit(with request: URLRequest) -> Bool { request.url?.host() == host }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let url = request.url!
        let what =
            "\(request.httpMethod ?? "") \(url.path().replacing("/api/v1/", with: ""))"
        let body = request.httpBody ?? request.httpBodyStream.map(Self.read) ?? Data()
        let answer = Self.answers[what]
        DispatchQueue.main.async { Self.requests.append((what, body)) }
        client?.urlProtocol(
            self,
            didReceive: HTTPURLResponse(
                url: url, statusCode: answer == nil ? 503 : 200, httpVersion: nil,
                headerFields: ["content-type": "application/json"])!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data((answer ?? #"{"message":"The host is offline"}"#).utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    private static func read(_ stream: InputStream) -> Data {
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while case let count = stream.read(&buffer, maxLength: buffer.count), count > 0 {
            data.append(contentsOf: buffer[..<count])
        }
        return data
    }

    static func sent(_ what: String) throws -> [String: Any] {
        let request = try #require(requests.last { $0.what == what })
        return try #require(
            try JSONSerialization.jsonObject(with: request.body) as? [String: Any])
    }
}

/// What the message box asks its server, and what it does with the answers.
@MainActor
@Suite(.serialized)
struct ComposerServerTests {
    private static let options = """
        {"providers":[{"id":"demo","pluginId":"demo","displayName":"Demo","logoUrl":null,"available":true,
          "capabilities":{"supportsServiceTier":false,"permissionModes":["accept-edits","full"]},
          "composerActions":[{"kind":"skills","trigger":"/"}]}],
         "permissionCeiling":"full","selectedOnlyModels":[],"modelLoadError":null,"models":[
          {"id":"large","model":"large","displayName":"Large","description":"","reasoningDiscovery":"known",
           "supportedReasoningEfforts":[{"reasoningEffort":"low","description":""},
            {"reasoningEffort":"medium","description":""}],"defaultReasoningEffort":"medium","isDefault":true},
          {"id":"small","model":"small","displayName":"Small","description":"","reasoningDiscovery":"known",
           "supportedReasoningEfforts":[{"reasoningEffort":"low","description":""}],
           "defaultReasoningEffort":"low","isDefault":false}]}
        """
    private static let defaults = """
        {"providerId":"demo","model":"large","permissionMode":"accept-edits","reasoningLevel":"medium",
         "serviceTier":"default","source":"client/turn/requested"}
        """

    private static let file = """
        {"kind":"path","source":"workspace","entryKind":"file","path":"docs/read.md","label":"read.md"}
        """

    private let settings: UserDefaults
    private let server: PromptServer

    init() {
        URLProtocol.registerClass(PromptStub.self)
        PromptStub.requests = []
        PromptStub.answers = [
            "GET system/config": #"{"generalSettings":{},"primaryHostId":"h1"}"#,
            "GET system/execution-options": Self.options,
            "GET threads/thr_1/default-execution-options": Self.defaults,
            "GET projects/proj_1/default-execution-options": Self.defaults,
        ]
        let name = "ComposerServerTests-\(UUID().uuidString)"
        settings = UserDefaults(suiteName: name)!
        let model = AppModel(
            defaults: settings, credentials: CredentialStore(service: "ComposerServerTests"))
        server = PromptServer(
            session: model.session(
                for: ServerProfile(
                    id: "p", label: "P", serverURL: URL(string: "http://\(PromptStub.host)")!,
                    mode: .direct)))
    }

    private func composer(
        at place: MessageBox.Place = .thread(
            ThreadReference(profileID: "p", threadID: "thr_1", projectID: "proj_1"))
    ) -> Composer {
        Composer(place: place, server: server, drafts: DraftStore(server: "p", settings: settings))
    }

    private func write(_ text: String, in composer: Composer) {
        composer.edit([.text(text)], from: text.utf16.count, to: text.utf16.count)
    }

    private func until(_ isSo: () -> Bool) async throws {
        for _ in 0..<500 where !isSo() { try await Task.sleep(for: .milliseconds(10)) }
        #expect(isSo())
    }

    private func hasAsked(_ what: String) -> Bool {
        PromptStub.requests.contains { $0.what == what }
    }

    @Test func knowsWhoAnswersAndHow() async {
        let composer = composer()
        await composer.readOptions()
        let options = composer.options
        #expect(options?.modelTitle == "Large" && options?.effort == "medium")
        #expect(options?.mode == "accept-edits" && options?.modes.map(\.id) == ["accept-edits", "full"])
        #expect(options?.triggers == ["/"] && options?.actions.map(\.kind) == [.skills])
    }

    @Test func sendsWithWhatWasChosen() async throws {
        PromptStub.answers["POST threads/thr_1/send"] = #"{"ok":true,"delivery":"sent"}"#
        let composer = composer()
        await composer.readOptions()
        composer.choose("small", as: .model)
        try await until { composer.options?.model == "small" }
        composer.edit(
            [.text("See "), .mention(text: "@read.md", resource: Self.file, label: "read.md")],
            from: 5, to: 5)
        composer.submit()
        try await until { hasAsked("POST threads/thr_1/send") }
        let body = try PromptStub.sent("POST threads/thr_1/send")
        #expect(body["model"] as? String == "small" && body["reasoningLevel"] as? String == "low")
        #expect(body["permissionMode"] as? String == "accept-edits")
        let piece = try #require((body["input"] as? [[String: Any]])?.first)
        #expect(piece["text"] as? String == "See @read.md")
        let mention = try #require((piece["mentions"] as? [[String: Any]])?.first)
        #expect(mention["start"] as? Int == 4 && mention["end"] as? Int == 12)
        #expect(!composer.hasMessage && composer.problem == nil)
    }

    @Test func takesBackWhatCouldNotBeSent() async throws {
        let composer = composer()
        write("One", in: composer)
        composer.submit()
        // Before there can be an answer.
        await Task.yield()
        #expect(!composer.hasMessage)
        write("Two", in: composer)
        try await until { composer.problem != nil }
        #expect(composer.problem == "The host is offline")
        #expect(composer.message.words.hasPrefix("One") && composer.message.words.hasSuffix("Two"))
    }

    @Test func sendsLater() async throws {
        PromptStub.answers["POST threads/thr_1/send"] = #"{"ok":true,"delivery":"queued"}"#
        let composer = composer()
        write("One", in: composer)
        composer.send(.later)
        #expect(composer.isScheduling)
        #expect(await composer.send(at: Date(timeIntervalSince1970: 1_900_000_000)) == nil)
        #expect(
            try PromptStub.sent("POST threads/thr_1/send")["sendAt"] as? Double == 1_900_000_000_000)
        #expect(!composer.isScheduling && !composer.hasMessage)
    }

    @Test func attachesAFile() async throws {
        PromptStub.answers["POST projects/proj_1/attachments"] =
            #"{"type":"localFile","path":"/a/a.txt","name":"a.txt","sizeBytes":2}"#
        PromptStub.answers["POST threads/thr_1/send"] = #"{"ok":true,"delivery":"sent"}"#
        let composer = composer()
        await composer.attach(MessageFile(name: "a.txt", type: "text/plain", data: Data("Hi".utf8)))?.value
        #expect(composer.attachments.map(\.name) == ["a.txt"] && composer.uploads.isEmpty)
        let upload = try #require(
            PromptStub.requests.last { $0.what == "POST projects/proj_1/attachments" })
        #expect(String(decoding: upload.body, as: UTF8.self).contains("\r\n\r\nHi\r\n--"))

        // It's a message without a word, too.
        composer.submit()
        try await until { hasAsked("POST threads/thr_1/send") }
        let input = try PromptStub.sent("POST threads/thr_1/send")["input"] as? [[String: Any]]
        #expect(input?.map { $0["type"] as? String } == ["localFile"])
        #expect(input?.first?["path"] as? String == "/a/a.txt")
    }

    @Test func startsAThread() async throws {
        PromptStub.answers.merge([
            "GET sidebar-bootstrap": """
                {"projects":[{"id":"proj_1","name":"Shop","kind":"standard","gitRemoteUrl":null,
                  "threads":[],"sources":[{"id":"s1","type":"local_path","hostId":"h1","path":"/shop"}]}],
                 "personalProject":{"id":"proj_personal","name":"Personal","kind":"personal",
                  "gitRemoteUrl":null,"threads":[],"sources":[]}}
                """,
            "GET hosts": #"[{"id":"h1","name":"Bee","type":"persistent","status":"connected"}]"#,
            "GET system/environment-providers": """
                {"providers":[{"id":"git-worktree","displayName":"New worktree","machineProviderId":null,
                  "requires":{"projectCheckout":false,"gitCheckout":true,"gitRemote":false,
                  "projectless":false},"inputs":{},"acceptsEmptyInputs":false,"machineAvailability":{}}]}
                """,
            "GET projects/proj_1/branches": #"{"branches":["main","dark"]}"#,
            "POST threads": #"{"id":"thr_2","projectId":"proj_1"}"#,
        ]) { $1 }
        let composer = composer(at: .newThread)
        var begun: ThreadReference?
        composer.onStart = { begun = $0 }
        let start = try #require(composer.start)
        write("One", in: composer)
        #expect(!composer.isReady)
        await start.open("proj_1")
        #expect(start.places?.machine == "h1" && start.places?.hasBranch == true && composer.isReady)
        #expect(await start.branches("") == ["main", "dark"])
        start.choose(branch: "dark")
        try await until { start.places?.environment?.contains("dark") == true }
        composer.submit()
        try await until { begun != nil }
        #expect(begun?.threadID == "thr_2" && begun?.projectID == "proj_1")
        let body = try PromptStub.sent("POST threads")
        #expect(body["projectId"] as? String == "proj_1" && body["providerId"] as? String == "demo")
        #expect(body["model"] as? String == "large")
        let environment = try #require(body["environment"] as? [String: Any])
        #expect(environment["environmentProviderId"] as? String == "git-worktree")
        #expect(!composer.hasMessage && !composer.isStarting)
    }

    @Test func looksBackAtWhatWasSent() async throws {
        PromptStub.answers["GET threads/thr_1/prompt-history"] = """
            [{"id":"a","createdAt":2,"input":[{"type":"text","text":"Last","mentions":[]}]},
             {"id":"b","createdAt":1,"input":[{"type":"text","text":"First","mentions":[]}]}]
            """
        let composer = composer()
        composer.began()
        #expect(composer.press(.up))
        try await until { composer.message.words == "Last" }
        #expect(composer.press(.up) && composer.message.words == "First")
        #expect(composer.press(.down) && composer.press(.down) && !composer.hasMessage)
    }
}
