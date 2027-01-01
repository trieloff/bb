import Foundation
import Testing
import UniformTypeIdentifiers

@testable import BBVision

/// What goes to a thread from another one or from another app.
@MainActor
struct SharingTests {
    /// Plays the server's part, and keeps what it's sent.
    @MainActor
    private final class Stub {
        var posts: [(path: String, body: [String: Any])] = []
        var uploads: [(name: String, project: String)] = []
        var fails = false
        /// What it says besides the threads there are.
        var answers: [String: String] = [:]

        nonisolated static let threads = """
            {"personalProject":{"id":"proj_personal","name":"Personal","threads":[]},"projects":[
              {"id":"proj_shop","name":"Web shop","threads":[
                {"id":"thr_old","projectId":"proj_shop","title":"Fix the checkout","runtime":
                  {"displayStatus":"idle"},"latestAttentionAt":1,"updatedAt":1000},
                {"id":"thr_new","projectId":"proj_shop","title":"Dark theme","runtime":
                  {"displayStatus":"idle"},"latestAttentionAt":1,"updatedAt":3000}]},
              {"id":"proj_attic","name":"Attic","threads":[
                {"id":"thr_pin","projectId":"proj_attic","title":"Search index","runtime":
                  {"displayStatus":"idle"},"latestAttentionAt":1,"updatedAt":2000,"pinnedAt":5}]}]}
            """

        func post(_ path: String, _ json: Data) throws -> Data {
            posts.append((path, try #require(try JSONSerialization.jsonObject(with: json) as? [String: Any])))
            if fails { throw ServerLink.Failure.status(500) }
            return Data(#"{"id":"thr_begun","projectId":"proj_attic"}"#.utf8)
        }

        func keep(_ file: MessageFile, _ project: String) -> Data {
            uploads.append((file.name, project))
            let type = file.type.hasPrefix("image/") ? "localImage" : "localFile"
            return Data(
                #"{"type":"\#(type)","path":"/kept/\#(file.name)","name":"\#(file.name)","sizeBytes":3}"#.utf8)
        }

        var server: SharingServer {
            SharingServer(
                get: { path, _ in Data(await self.answers[path, default: Self.threads].utf8) },
                post: { try await self.post($0, $1) },
                upload: { await self.keep($0, $1) })
        }
    }

    private func file(_ name: String, _ type: String) -> SharedFile {
        SharedFile(name: name, isPicture: type.hasPrefix("image/")) {
            MessageFile(name: name, type: type, data: Data("abc".utf8))
        }
    }

    @Test func quotesAMessageBelowTheNote() {
        let matter = SharedMatter(
            text: "Two are left.\n\n| A | B |\n", origin: .init(threadID: "thr_a", message: 42))
        #expect(
            matter.words(under: " Take these. ")
                == "Take these.\n\nFrom @thread:thr_a#msg=42:\n\n> Two are left.\n>\n> | A | B |")
        #expect(SharedMatter(text: "x", origin: .init(threadID: "thr_a")).words(under: "") == "From @thread:thr_a:\n\n> x")
    }

    @Test func keepsWordsOfAnotherAppAsTheyAre() throws {
        let page = try #require(URL(string: "https://example.com/a"))
        #expect(SharedMatter(text: "A page", links: [page]).words(under: "") == "A page\n\nhttps://example.com/a")
        #expect(SharedMatter(text: "See https://example.com/a", links: [page]).words(under: "") == "See https://example.com/a")
        #expect(SharedMatter().words(under: "") == "")
    }

    @Test func takesTheBestOfWhatAnAppOffers() {
        #expect(SharedItems.kind(of: [.url, .jpeg]) == .file(.jpeg))
        #expect(SharedItems.kind(of: [.quickTimeMovie, .fileURL]) == .file(.quickTimeMovie))
        #expect(SharedItems.kind(of: [.fileURL, .pdf]) == .file(.pdf))
        #expect(SharedItems.kind(of: [.fileURL, .plainText]) == .file(.plainText))
        #expect(SharedItems.kind(of: [.fileURL]) == .place)
        #expect(SharedItems.kind(of: [.plainText, .url]) == .link)
        #expect(SharedItems.kind(of: [.utf8PlainText]) == .text)
        #expect(SharedItems.kind(of: [.vCard]) == .file(.vCard))
        #expect(SharedItems.kind(of: []) == nil)
    }

    @Test func readsWhatAnAppHandsOver() async throws {
        let item = NSExtensionItem()
        item.attributedContentText = NSAttributedString(string: "Example page")
        item.attachments = [
            NSItemProvider(object: NSURL(string: "https://example.com/a")!),
            NSItemProvider(object: "Some words" as NSString),
        ]
        let items = await SharedItems([item])
        #expect(items.matter.text == "Example page\n\nSome words")
        #expect(items.matter.links.map(\.absoluteString) == ["https://example.com/a"])
        #expect(items.files.isEmpty && !items.isEmpty)

        let same = NSExtensionItem()
        same.attributedContentText = NSAttributedString(string: "Some words")
        same.attachments = [NSItemProvider(object: "Some words" as NSString)]
        #expect(await SharedItems([same]).matter.text == "Some words")
    }

    @Test func listsWhereItCanGo() async {
        let desk = SharingDesk(
            SharedMatter(text: "x", origin: .init(threadID: "thr_old")), project: "proj_shop",
            server: Stub().server)
        await desk.load()
        #expect(desk.found.map(\.id) == ["thr_pin", "thr_new"])
        #expect(desk.projects.map(\.id) == ["proj_attic", "proj_shop", "proj_personal"])
        #expect(desk.projectID == "proj_shop" && !desk.canSend)
        desk.search = "shop dark"
        #expect(desk.found.map(\.id) == ["thr_new"])
        desk.isSearching = true
        desk.choose(.thread("thr_new"))
        #expect(!desk.isSearching && desk.canSend)
        #expect(desk.found.map(\.id) == ["thr_new", "thr_pin"])
    }

    @Test func sendsToAThreadAndUploadsOnlyOnce() async throws {
        let stub = Stub()
        let desk = SharingDesk(
            SharedMatter(text: "Look"), files: [file("a.png", "image/png"), file("b.pdf", "application/pdf")],
            server: stub.server)
        await desk.load()
        desk.choose(.thread("thr_pin"))
        stub.fails = true
        #expect(await desk.send() == nil)
        #expect(desk.problem != nil && desk.canSend)
        stub.fails = false
        #expect(await desk.send() == .init(threadID: "thr_pin", projectID: "proj_attic"))
        #expect(stub.uploads.map(\.name) == ["a.png", "b.pdf"])
        #expect(stub.uploads.allSatisfy { $0.project == "proj_attic" })
        let sent = try #require(stub.posts.last)
        #expect(sent.path == "threads/thr_pin/send" && sent.body["mode"] as? String == "queue-if-active")
        let input = try #require(sent.body["input"] as? [[String: Any]])
        #expect(input.map { $0["type"] as? String } == ["text", "localImage", "localFile"])
        #expect(input[1]["name"] == nil && input[2]["name"] as? String == "b.pdf")
    }

    @Test func beginsAThreadAsItsProjectUsuallyDoes() async throws {
        let stub = Stub()
        let desk = SharingDesk(SharedMatter(text: "Look"), server: stub.server)
        await desk.load()
        desk.choose(project: "proj_attic")
        #expect(await desk.send() == .init(threadID: "thr_begun", projectID: "proj_attic"))
        let sent = try #require(stub.posts.last)
        #expect(sent.path == "threads" && sent.body["projectId"] as? String == "proj_attic")
        #expect(sent.body["environment"] as? [String: String] == ["type": "project-default"])
    }

    private static let offers = """
        {"providers":[{"id":"demo","available":true,"capabilities":{"permissionModes":["accept-edits","full"]}}],
         "models":[{"model":"large","supportedReasoningEfforts":[{"reasoningEffort":"low"},
          {"reasoningEffort":"high"}],"defaultReasoningEffort":"low"}],"selectedOnlyModels":[],"modelLoadError":null}
        """

    @Test func beginsAThreadWithTheAgentChosenLast() async throws {
        let name = "SharingTests-\(UUID().uuidString)"
        let (old, settings) = (UserDefaults(suiteName: name)!, UserDefaults(suiteName: "\(name)-shared")!)
        defer {
            old.removePersistentDomain(forName: name)
            settings.removePersistentDomain(forName: "\(name)-shared")
        }
        // As the app had it before the share sheet could read it.
        var choices = NewThreadChoices(in: old)
        choices.choose("demo", as: .provider, of: nil)
        choices.choose("large", as: .model, of: "demo")
        choices.choose("high", as: .effort, of: "demo")
        choices.keep(in: old)
        NewThreadChoices.move(from: old, to: settings)
        #expect(NewThreadChoices(in: settings) == choices && NewThreadChoices(in: old).provider == nil)

        let stub = Stub()
        let usual = "projects/proj_attic/default-execution-options"
        func send() async throws -> [String: Any] {
            let desk = SharingDesk(SharedMatter(text: "Look"), server: stub.server, settings: settings)
            await desk.load()
            desk.choose(project: "proj_attic")
            #expect(await desk.send() != nil)
            return try #require(stub.posts.last).body
        }
        stub.answers = [
            "system/execution-options": Self.offers,
            usual: #"{"providerId":"other","permissionMode":"accept-edits"}"#,
        ]
        let body = try await send()
        #expect(body["providerId"] as? String == "demo" && body["model"] as? String == "large")
        #expect(body["reasoningLevel"] as? String == "high")
        #expect(body["permissionMode"] as? String == "accept-edits")
        let sources = try #require(body["executionInputSources"] as? [String: String])
        #expect(Set(sources.keys) == ["providerId", "model", "reasoningLevel", "permissionMode"])
        #expect(body["environment"] as? [String: String] == ["type": "project-default"])

        // An agent that can't keep to the project's permission, and a model that's gone.
        stub.answers[usual] = #"{"providerId":"other","permissionMode":"auto"}"#
        #expect(try await send()["providerId"] == nil)
        stub.answers[usual] = "null"
        #expect(try await send()["providerId"] as? String == "demo")
        stub.answers["system/execution-options"] = Self.offers.replacing("large", with: "small")
        #expect(try await send()["providerId"] == nil)
        // Without an answer.
        stub.answers["system/execution-options"] = nil
        #expect(try await send()["providerId"] == nil)
    }

    /// As they look in the app, or as their names say where the server doesn't.
    @Test func showsWhatTheThreadsLookLike() async throws {
        let stub = Stub()
        let post: @Sendable (String, Data) async throws -> Data = { _, _ in
            Data(
                #"{"ok":true,"result":{"covers":[{"threadId":"thr_old","hue":52,"hueFrom":"hand","pictures":[{"hash":"ab12","width":1,"height":1,"from":"shown"}]}]}}"#.utf8)
        }
        var server = stub.server
        server.post = post
        let desk = SharingDesk(SharedMatter(text: "Look"), server: server)
        await desk.load()
        let (old, new) = (try #require(desk.threads.first { $0.id == "thr_old" }), try #require(desk.threads.first { $0.id == "thr_new" }))
        #expect(desk.look(of: old) == nil, "It has a colour before the server gave it one")
        await desk.readLooks()
        #expect(desk.look(of: old)?.hue == 52 && desk.look(of: old)?.picture == "ab12")
        #expect(desk.look(of: new)?.hue == Cover(threadID: "thr_new", name: "Web shop", isAlone: false).hue)
    }

    /// The plugin takes no more than 500 at a time.
    @Test func asksForTheLooksOfItsOwnThreads() async throws {
        let stub = Stub()
        let threads = (0..<501).map {
            #"{"id":"thr_\#($0)","projectId":"proj_shop","title":"Old","runtime":{"displayStatus":"idle"},"latestAttentionAt":1,"updatedAt":\#(1000 - $0)}"#
        }
        stub.answers["sidebar-bootstrap"] = """
            {"personalProject":{"id":"proj_personal","name":"Personal","threads":[]},"projects":[
              {"id":"proj_shop","name":"Web shop","threads":[\(threads.joined(separator: ","))]}]}
            """
        let desk = SharingDesk(SharedMatter(text: "Look"), server: stub.server)
        await desk.load()
        await desk.readLooks()
        let asked = stub.posts.map { $0.body["threadIds"] as? [String] ?? [] }
        #expect(asked.map(\.count) == [500, 1])
        #expect(asked.flatMap(\.self) == desk.threads.map(\.id))
    }

    @Test func writesTheSameFormToAFile() throws {
        let file = MessageFile(name: "a \"b\".txt", type: "text/plain", data: Data("abc".utf8))
        let place = try file.writeForm("bb-1")
        defer { try? FileManager.default.removeItem(at: place) }
        #expect(try Data(contentsOf: place) == file.form("bb-1"))
    }
}
