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
                url: url, statusCode: answer == nil ? 500 : 200, httpVersion: nil,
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

    /// What there is to know for a new thread.
    private static let toBegin = [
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
    ]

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
        Composer(
            place: place, server: server, drafts: DraftStore(server: "p", settings: settings),
            settings: settings)
    }

    private func write(_ text: String, in composer: Composer) {
        composer.edit([.text(text)], from: text.utf16.count, to: text.utf16.count)
    }

    private func until(_ isSo: () -> Bool) async throws {
        // All tests run at once, and the Mac may have other work.
        for _ in 0..<2000 where !isSo() { try await Task.sleep(for: .milliseconds(10)) }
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

    // MARK: - An agent that searches

    @Test func hasAnAgentSearchWithTheLeastReasoning() async throws {
        PromptStub.answers["GET projects/proj_personal/new-thread-execution"] =
            #"{"providerId":"demo","model":"large"}"#
        PromptStub.answers["GET projects/proj_personal/default-execution-options"] = Self.defaults
        PromptStub.answers["GET projects/proj_personal/commands"] = """
            {"commands":[{"name":"bb-cli","source":"skill","origin":"user","description":"bb",
              "argumentHint":null,"submitOnSelect":false}]}
            """
        PromptStub.answers["POST threads"] = #"{"id":"thr_9","projectId":"proj_personal"}"#
        let search = AgentSearch(server: server)
        let query = Searcher.Query("kettle", tokens: [.project(id: "proj_1", name: "Shop")], scope: .settled)
        #expect(await search.start(for: query)?.threadID == "thr_9")
        let body = try PromptStub.sent("POST threads")
        #expect(body["projectId"] as? String == "proj_personal" && body["providerId"] as? String == "demo")
        #expect(body["model"] as? String == "large" && body["reasoningLevel"] as? String == "low")
        // The one chosen last, not the usual "auto".
        #expect(body["permissionMode"] as? String == "accept-edits")
        let sources = try #require(body["executionInputSources"] as? [String: String])
        #expect(sources["permissionMode"] == "explicit")
        // With "app", the next new thread would begin with as little.
        #expect(body["origin"] as? String == "sdk")
        let text = try #require((body["input"] as? [[String: Any]])?.first?["text"] as? String)
        #expect(text.hasPrefix("/bb-cli Find this in bb: “kettle”"))
        #expect(text.contains("Look first in the project “Shop” (proj_1), among settled threads."))
    }

    @Test func hasNoAgentSearchWithMorePermission() async {
        PromptStub.answers["GET projects/proj_personal/default-execution-options"] = Self.defaults
        PromptStub.answers["GET system/execution-options"] = Self.options
            .replacing(#"["accept-edits","full"]"#, with: #"["full"]"#)
        let search = AgentSearch(server: server)
        #expect(await search.start(for: Searcher.Query("kettle")) == nil)
        #expect(search.problem?.reason == "No agent keeps to the permission you chose.")
        #expect(!hasAsked("POST threads"))
    }

    @Test func saysWhyNoAgentSearches() async {
        let search = AgentSearch(server: server)
        #expect(await search.start(for: Searcher.Query("kettle")) == nil)
        #expect(search.problem?.reason == "The host is offline" && !search.isStarting)
        // An older server that has had no thread there, and no agents.
        PromptStub.answers["GET projects/proj_personal/default-execution-options"] = "null"
        PromptStub.answers["GET system/execution-options"] = """
            {"providers":[],"permissionCeiling":"full","models":[],"selectedOnlyModels":[],"modelLoadError":null}
            """
        #expect(await search.start(for: Searcher.Query("kettle")) == nil)
        #expect(search.problem?.reason == "There's no agent to ask.")
    }

    @Test func sendsOnceHoweverOftenItsPressed() async throws {
        PromptStub.answers["POST threads/thr_1/send"] = #"{"ok":true,"delivery":"sent"}"#
        let composer = composer()
        write("One", in: composer)
        composer.submit()
        composer.submit()
        try await until { hasAsked("POST threads/thr_1/send") }
        try await Task.sleep(for: .milliseconds(200))
        #expect(PromptStub.requests.filter { $0.what == "POST threads/thr_1/send" }.count == 1)
        #expect(composer.problem == nil)
    }

    @Test func tellsOnlyOfWhatWasSentSince() async throws {
        PromptStub.answers["POST threads/thr_1/send"] = #"{"ok":true,"delivery":"sent"}"#
        let composer = composer()
        var sent: [String] = []
        func hasSettled(_ count: Int) async throws {
            try await until { PromptStub.requests.count { $0.what == "POST threads/thr_1/send" } == count }
            try await Task.sleep(for: .milliseconds(200))
        }
        write("One", in: composer)
        composer.submit()
        await Task.yield()
        #expect(!composer.hasMessage)
        // The first is on its way.
        composer.watch = SendWatch { _ in sent.append("a") }
        try await hasSettled(1)
        #expect(sent == [] && composer.watch != nil)

        write("Two", in: composer)
        composer.submit()
        try await hasSettled(2)
        #expect(sent == ["a"] && composer.watch == nil)

        // Forgotten while the third is on its way, for another.
        composer.watch = SendWatch { _ in sent.append("b") }
        write("Three", in: composer)
        composer.submit()
        await Task.yield()
        #expect(!composer.hasMessage)
        composer.watch = SendWatch { _ in sent.append("c") }
        try await hasSettled(3)
        #expect(sent == ["a"])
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

    @Test func sendsLaterOnceHoweverOftenItsPressed() async throws {
        PromptStub.answers["POST threads/thr_1/send"] = #"{"ok":true,"delivery":"queued"}"#
        let composer = composer()
        write("One", in: composer)
        let date = Date(timeIntervalSince1970: 1_900_000_000)
        async let first = composer.send(at: date)
        async let second = composer.send(at: date)
        #expect(await [first, second] == [nil, nil])
        // The sheet is still on its way out.
        #expect(await composer.send(at: date) == nil)
        try await until { hasAsked("POST threads/thr_1/send") }
        #expect(PromptStub.requests.filter { $0.what == "POST threads/thr_1/send" }.count == 1)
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

    // MARK: - Screenshots

    private func shots(_ names: String...) async throws -> (Composer, ShotFolder, ShotSamples) {
        let samples = try ShotSamples()
        for (minutes, name) in names.enumerated() { try samples.add(name, ago: Double(minutes)) }
        let folder = ShotFolder(settings: settings)
        try folder.keep(samples.folder)
        let composer = Composer(
            place: .thread(ThreadReference(profileID: "p", threadID: "thr_1", projectID: "proj_1")),
            server: server, drafts: DraftStore(server: "p", settings: settings),
            tray: ShotTray(folder: folder, settings: settings))
        composer.tray.isOn = true
        await composer.tray.open()
        return (composer, folder, samples)
    }

    private func answerUpload(_ name: String) {
        PromptStub.answers["POST projects/proj_1/attachments"] =
            #"{"type":"localImage","path":"/a/\#(name)","name":"\#(name)","sizeBytes":2}"#
    }

    @Test func takesScreenshotsAlongAndBackAgain() async throws {
        let (composer, folder, samples) = try await shots("a.png", "b.png")
        defer { samples.remove() }
        answerUpload("a.png")
        composer.choose(folder.shots[0], in: folder)
        // Marked at once, not once the server has it.
        #expect(composer.chosenShots == [folder.shots[0].id] && !composer.isReady)
        try await until { composer.uploads.isEmpty }
        #expect(composer.attachments.map(\.name) == ["a.png"] && composer.isReady && composer.tray.isOpen)
        answerUpload("b.png")
        composer.choose(folder.shots[1], in: folder)
        try await until { composer.uploads.isEmpty }
        #expect(composer.chosenShots == Set(folder.shots.map(\.id)))
        composer.choose(folder.shots[0], in: folder)
        #expect(composer.attachments.map(\.name) == ["b.png"] && composer.chosenShots == [folder.shots[1].id])
        // Taken out in the box, it isn't chosen in the tray either.
        composer.remove(composer.attachments[0])
        #expect(composer.chosenShots.isEmpty)
        // One taken back before the server had it doesn't come after all.
        composer.choose(folder.shots[0], in: folder)
        composer.choose(folder.shots[0], in: folder)
        await composer.tray.arriving?.value
        #expect(composer.chosenShots.isEmpty && composer.attachments.isEmpty && composer.uploads.isEmpty)
    }

    @Test func saysSoIfAScreenshotIsGone() async throws {
        let (composer, folder, samples) = try await shots("a.png", "b.png")
        defer { samples.remove() }
        answerUpload("b.png")
        let shots = folder.shots
        try FileManager.default.removeItem(at: shots[0].url)
        composer.choose(shots[0], in: folder)
        await composer.tray.arriving?.value
        #expect(composer.problem?.hasPrefix("a.png") == true && composer.chosenShots.isEmpty)
        composer.choose(shots[1], in: folder)
        await composer.tray.arriving?.value
        #expect(composer.chosenShots == [shots[1].id] && composer.attachments.map(\.name) == ["b.png"])
    }

    @Test func takesARecordingAlong() async throws {
        let (composer, folder, samples) = try await shots("a.png")
        defer { samples.remove() }
        let movie = try await ShotSamples.movie()
        try samples.add("b.mov", ago: 5, movie: movie)
        await composer.tray.open()
        #expect(folder.shots.map(\.url.lastPathComponent) == ["a.png", "b.mov"])
        PromptStub.answers["POST projects/proj_1/attachments"] =
            #"{"type":"localFile","path":"/a/b.mov","name":"b.mov","sizeBytes":2,"mimeType":"video/quicktime"}"#
        composer.choose(folder.shots[1], in: folder)
        #expect(composer.chosenShots == [folder.shots[1].id] && !composer.isReady)
        // One can write meanwhile.
        write("Look", in: composer)
        await composer.tray.arriving?.value
        #expect(composer.attachments.map(\.name) == ["b.mov"] && composer.isReady)
        #expect(composer.problem == nil && composer.message.words == "Look")
        try await until { hasAsked("POST projects/proj_1/attachments") }
        let body = try #require(PromptStub.requests.last { $0.what == "POST projects/proj_1/attachments" }).body
        #expect(body.range(of: Data(#"filename="b.mov""#.utf8)) != nil)
        #expect(body.range(of: Data("Content-Type: video/quicktime".utf8)) != nil)
        #expect(body.range(of: movie) != nil)
    }

    @Test func stopsReadingOneThatIsTakenOutWithoutAWord() async throws {
        let (composer, folder, samples) = try await shots("a.png")
        defer { samples.remove() }
        answerUpload("a.png")
        let (begins, begin) = AsyncStream<Void>.makeStream()
        composer.attach("long.mov", shot: "long") {
            begin.finish()
            try await Task.sleep(for: .seconds(600))
            throw MessageFile.Unfit.tooLong
        }
        for await _ in begins {}
        composer.choose(folder.shots[0], in: folder)
        composer.putBack(shot: "long")
        // The next one goes on at once.
        await composer.tray.arriving?.value
        #expect(composer.problem == nil && composer.uploads.isEmpty)
        #expect(composer.attachments.map(\.name) == ["a.png"])
    }

    @Test func followsTheSystemsOwnView() async throws {
        let (composer, folder, samples) = try await shots("a.png", "b.png")
        defer { samples.remove() }
        let providers = folder.shots.compactMap { NSItemProvider(contentsOf: $0.url) }
        answerUpload("a.png")
        composer.follow(shots: [("A", providers[0])])
        await composer.tray.arriving?.value
        answerUpload("b.png")
        // It tells all of them each time.
        composer.follow(shots: [("A", NSItemProvider()), ("B", providers[1])])
        await composer.tray.arriving?.value
        #expect(composer.chosenShots == ["A", "B"] && composer.attachments.count == 2)
        composer.follow(shots: [("B", NSItemProvider())])
        #expect(composer.chosenShots == ["B"] && composer.attachments.map(\.name) == ["b.png"])
    }

    @Test func closesTheTrayToWriteAndToSend() async throws {
        PromptStub.answers["POST threads/thr_1/send"] = #"{"ok":true,"delivery":"sent"}"#
        let (composer, folder, samples) = try await shots("a.png")
        defer { samples.remove() }
        answerUpload("a.png")
        composer.choose(folder.shots[0], in: folder)
        await composer.tray.arriving?.value
        write("Look", in: composer)
        #expect(!composer.tray.isOpen && composer.attachments.count == 1)
        await composer.tray.open()
        composer.submit()
        try await until { hasAsked("POST threads/thr_1/send") }
        #expect(!composer.tray.isOpen && composer.chosenShots.isEmpty)
    }

    @Test func startsAThread() async throws {
        PromptStub.answers.merge(Self.toBegin) { $1 }
        let composer = composer(at: .newThread)
        var begun: ThreadReference?
        composer.onStart = { thread, _ in begun = thread }
        var sent: [String] = []
        composer.watch = SendWatch { sent.append($0.threadID) }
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
        #expect(sent == ["thr_2"] && composer.watch == nil)
        let body = try PromptStub.sent("POST threads")
        #expect(body["projectId"] as? String == "proj_1" && body["providerId"] as? String == "demo")
        #expect(body["model"] as? String == "large")
        let environment = try #require(body["environment"] as? [String: Any])
        #expect(environment["environmentProviderId"] as? String == "git-worktree")
        #expect(!composer.hasMessage && !composer.isStarting)
    }

    /// Two projects, the first with a thread, and all there is to run one in.
    private func answerWithPlaces() {
        PromptStub.answers.merge(Self.toBegin) { $1 }
        PromptStub.answers["GET sidebar-bootstrap"] = """
            {"projects":[{"id":"proj_1","name":"Shop","kind":"standard","gitRemoteUrl":null,
              "threads":[{"id":"thr_1","title":"One","environmentId":"env_1","latestAttentionAt":1}],
              "sources":[{"id":"s1","type":"local_path","hostId":"h1","path":"/shop"}]},
              {"id":"proj_2","name":"Docs","kind":"standard","gitRemoteUrl":null,"threads":[],
              "sources":[{"id":"s2","type":"local_path","hostId":"h1","path":"/docs"}]}],
             "personalProject":{"id":"proj_personal","name":"Personal","kind":"personal",
              "gitRemoteUrl":null,"threads":[],"sources":[]}}
            """
        func provider(_ id: String, _ needs: String) -> String {
            """
            {"id":"\(id)","displayName":"\(id)","machineProviderId":null,"requires":{"projectCheckout":
             \(needs == "checkout"),"gitCheckout":\(needs == "git"),"gitRemote":false,"projectless":
             \(needs == "none")},"inputs":null,"acceptsEmptyInputs":true,"machineAvailability":{}}
            """
        }
        PromptStub.answers["GET system/environment-providers"] = """
            {"providers":[\(provider("project-checkout", "checkout")),\(provider("git-worktree", "git")),
             \(provider("personal-workspace", "none"))]}
            """
    }

    @Test func remembersThePlace() async throws {
        answerWithPlaces()
        /// As after the app was started again.
        func begin(_ project: String) async -> ThreadStart {
            let start = ThreadStart(server: server, settings: settings)
            await start.open(project)
            return start
        }
        let first = await begin("proj_1")
        #expect(first.places?.place == "project-checkout")
        first.choose(place: "git-worktree")
        try await until { first.places?.place == "git-worktree" }
        #expect(await begin("proj_1").places?.place == "git-worktree")

        // In another project as well, and in the same window.
        await first.open("proj_2")
        #expect(first.places?.place == "git-worktree")

        // Another thread's place is only for once.
        let second = await begin("proj_1")
        second.choose(place: "reuse")
        try await until { second.places?.place == "reuse" }
        #expect(await begin("proj_1").places?.place == "git-worktree")

        // Without a project there's none, which changes nothing for the others.
        let third = await begin("proj_personal")
        #expect(third.places?.place == "personal-workspace")
        third.choose(place: "personal-workspace")
        #expect(await begin("proj_1").places?.place == "git-worktree")
    }

    @Test func usesAnotherThreadsPlaceOnlyOnce() async throws {
        answerWithPlaces()
        // The window's own, which is there as long as the window.
        let composer = composer(at: .newThread)
        let start = try #require(composer.start)
        var begun = 0
        composer.onStart = { _, _ in begun += 1 }
        await start.open("proj_1")
        start.choose(place: "git-worktree")
        try await until { start.places?.place == "git-worktree" }
        start.choose(place: "reuse")
        try await until { start.places?.place == "reuse" }
        try await until { composer.options?.selection != nil }
        write("One", in: composer)
        composer.submit()
        try await until { begun == 1 }
        let environment = try PromptStub.sent("POST threads")["environment"] as? [String: Any]
        #expect(environment?["type"] as? String == "reuse")
        await start.open("proj_1")
        try await until { start.places?.place == "git-worktree" }

        // Nor is it there again after the page was closed without sending.
        start.choose(place: "reuse")
        try await until { start.places?.place == "reuse" }
        start.forgetWhatWasForOne()
        await start.open("proj_1")
        try await until { start.places?.place == "git-worktree" }
    }

    // MARK: - Who answers a new thread

    /// Two agents with the same models. The first project usually has one, the second the other.
    private func answerWithAgents() {
        answerWithPlaces()
        let demo = Self.agent("demo")
        let other = Self.agent("other")
        PromptStub.answers["GET system/execution-options"] = Self.options
            .replacing(demo, with: "\(demo),\(other)")
        PromptStub.answers["GET projects/proj_2/default-execution-options"] = """
            {"providerId":"other","model":"small","permissionMode":"full","reasoningLevel":"low",
             "serviceTier":"default","source":"client/turn/requested"}
            """
        PromptStub.answers["GET projects/proj_personal/default-execution-options"] = "null"
    }

    private static func agent(_ id: String) -> String {
        """
        {"id":"\(id)","pluginId":"demo","displayName":"Demo","logoUrl":null,"available":true,
          "capabilities":{"supportsServiceTier":false,"permissionModes":["accept-edits","full"]},
          "composerActions":[{"kind":"skills","trigger":"/"}]}
        """
    }

    /// The page for a new thread as after the app was started again.
    private func begin(_ project: String) async -> Composer {
        let composer = composer(at: .newThread)
        await composer.start?.open(project)
        return composer
    }

    private func answers(_ composer: Composer) -> [String?] {
        [composer.options?.providerId, composer.options?.model, composer.options?.effort]
    }

    @Test func beginsWithTheAgentChosenLastInEveryProject() async throws {
        answerWithAgents()
        #expect(await answers(begin("proj_1")) == ["demo", "large", "medium"])
        #expect(await answers(begin("proj_2")) == ["other", "small", "low"])

        let first = await begin("proj_1")
        first.choose("low", as: .effort)
        first.choose("full", as: .mode)
        try await until { first.options?.effort == "low" && first.options?.mode == "full" }
        // The agent and model beside it as well, but no permission.
        #expect(await answers(begin("proj_1")) == ["demo", "large", "low"])
        #expect(await begin("proj_1").options?.mode == "accept-edits")
        #expect(await answers(begin("proj_personal")) == ["demo", "large", "low"])
        let second = await begin("proj_2")
        #expect(answers(second) == ["demo", "large", "low"] && second.options?.mode == "full")

        // The server would take its project's own for what isn't said to be chosen.
        write("One", in: second)
        second.submit()
        try await until { hasAsked("POST threads") }
        let body = try PromptStub.sent("POST threads")
        #expect(body["providerId"] as? String == "demo" && body["model"] as? String == "large")
        #expect(body["reasoningLevel"] as? String == "low")
        let sources = try #require(body["executionInputSources"] as? [String: String])
        #expect(Set(sources.keys) == ["providerId", "model", "reasoningLevel", "permissionMode"])
        // As shown. The project's usual agent is another, and "auto" may do more than some allow.
        #expect(body["permissionMode"] as? String == "full")
    }

    @Test func remembersEachAgentsModel() async throws {
        answerWithAgents()
        let composer = await begin("proj_1")
        composer.choose("small", as: .model)
        try await until { composer.options?.model == "small" }
        composer.choose("other", as: .provider)
        try await until { composer.options?.providerId == "other" }
        // Its usual model came along, which isn't the one that project has for it.
        #expect(await answers(begin("proj_2")).prefix(2) == ["other", "large"])
        composer.choose("demo", as: .provider)
        try await until { composer.options?.providerId == "demo" }
        #expect(await answers(begin("proj_2")).prefix(2) == ["demo", "small"])
    }

    @Test func hasTheUsualAgentWhereTheChosenOneIsNot() async throws {
        answerWithAgents()
        let composer = await begin("proj_1")
        composer.choose("low", as: .effort)
        try await until { composer.options?.effort == "low" }
        let all = PromptStub.answers["GET system/execution-options"]
        PromptStub.answers["GET system/execution-options"] = Self.options
            .replacing(#""id":"demo""#, with: #""id":"other""#)
        #expect(await answers(begin("proj_2")) == ["other", "small", "low"])
        PromptStub.answers["GET system/execution-options"] = all
        #expect(await answers(begin("proj_personal")) == ["demo", "large", "low"])
    }

    @Test func leavesNewThreadsAloneInAThreadAndForACoordinator() async throws {
        answerWithAgents()
        let thread = composer()
        await thread.readOptions()
        thread.choose("small", as: .model)
        try await until { thread.options?.model == "small" }
        #expect(await answers(begin("proj_2")) == ["other", "small", "low"])

        PromptStub.answers["POST plugins/decisions/rpc/coordinatorSetup"] =
            #"{"ok":true,"result":{"title":"A","brief":"B","coordinators":[]}}"#
        let composer = await begin("proj_1")
        let start = try #require(composer.start)
        start.wantsCoordinator = true
        composer.choose("small", as: .model)
        start.choose(place: "git-worktree")
        try await until { composer.options?.model == "small" && start.places?.place == "git-worktree" }
        #expect(await answers(begin("proj_2")) == ["other", "small", "low"])
        // Once it isn't to be one, it's as before.
        start.wantsCoordinator = false
        try await until { composer.options?.model == "large" && start.places?.place == "project-checkout" }
    }

    /// A new thread for a project whose plugin has this ready for a coordinator.
    private func start(_ setup: String?) async throws -> (Composer, ThreadStart) {
        PromptStub.answers.merge(Self.toBegin) { $1 }
        PromptStub.answers["POST plugins/decisions/rpc/coordinatorSetup"] = setup
        let composer = composer(at: .newThread)
        let start = try #require(composer.start)
        await start.open("proj_1")
        return (composer, start)
    }

    @Test func startsACoordinator() async throws {
        PromptStub.answers["POST plugins/decisions/rpc/startCoordinator"] =
            #"{"ok":true,"result":{"ok":true,"hasCheck":false,"reason":"Automations are off"}}"#
        let (composer, start) = try await start(
            #"{"ok":true,"result":{"title":"Demo Coordinator","brief":"Look after Demo.","coordinators":[]}}"#)
        var end: (ThreadReference, String?)?
        composer.onStart = { end = ($0, $1) }
        #expect(start.canMakeCoordinator && !composer.isReady)
        start.wantsCoordinator = true
        // The brief is enough to begin with.
        #expect(composer.isReady)
        write("Begin with the docs.", in: composer)
        composer.submit()
        try await until { end != nil }
        let body = try PromptStub.sent("POST threads")
        let text = (body["input"] as? [[String: Any]])?.compactMap { $0["text"] as? String }.joined()
        #expect(text == "Look after Demo.\n\nBegin with the docs.")
        #expect(body["title"] as? String == "Demo Coordinator")
        let started = try PromptStub.sent("POST plugins/decisions/rpc/startCoordinator")
        #expect(started["threadId"] as? String == "thr_2")
        #expect(end?.0.threadID == "thr_2" && end?.1 == "Automations are off")
        #expect(!start.wantsCoordinator)
    }

    @Test func offersACoordinatorOnlyWhereThereIsNone() async throws {
        let (_, covered) = try await start(
            #"{"ok":true,"result":{"title":"A","brief":"B","coordinators":["thr_9"]}}"#)
        covered.wantsCoordinator = true
        #expect(!covered.canMakeCoordinator && !covered.makesCoordinator)
        // Without the plugin.
        let (composer, start) = try await start(nil)
        #expect(start.isReady && !start.canMakeCoordinator && !composer.isReady)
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
