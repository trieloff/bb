import Foundation
import Testing

@testable import BBVision

@MainActor
struct LinkActTests {
    private func call(_ rest: String, _ scheme: String = "bbvision") throws -> LinkCall {
        let url = try #require(URL(string: "\(scheme)://x-callback-url/\(rest)"))
        guard case .call(let call)? = AppModel.link(url, on: "p") else { throw URLError(.badURL) }
        return call
    }

    private func act(_ rest: String) throws -> LinkAct? {
        if case .success(.act(let act)) = try call(rest).deed { act } else { nil }
    }

    // MARK: - Reading the link

    @Test func actsOnlyWithAKey() throws {
        #expect(try act("reply?key=k&thread=thr_a&text=Go") == .send("Go", threadID: "thr_a"))
        #expect(try act("new-thread?key=k&text=Go") == .begin("Go", projectID: "proj_personal"))
        #expect(try act("settle?key=k&thread=thr_a") == .settle(threadID: "thr_a"))
        #expect(
            try act("answer?key=k&entry=e&choice=a&choice=b")
                == .answer(.init(entryID: "e", choices: ["a", "b"])))
        // Without one, these fill in the box and the rest does nothing.
        #expect(try call("reply?thread=thr_a&text=Go").deed == .success(.reply(text: "Go", threadID: "thr_a")))
        for rest in ["settle?thread=a", "snooze?thread=a&minutes=5", "answer?entry=e&choice=a", "waiting", "read?thread=a"] {
            #expect(try call(rest).deed == .failure(.noKey), "\(rest)")
        }
    }

    @Test func refusesAKeyAnotherAppMayGet() throws {
        #expect(try call("reply?key=k&thread=thr_a&text=Go", "bb").deed == .failure(.exposedKey))
        #expect(try call("open?key=k&path=work", "BB").deed == .failure(.exposedKey))
    }

    @Test func refusesHalfALink() throws {
        for rest in [
            "reply?key=k&thread=thr_a", "reply?key=k&text=Go", "new-thread?key=k", "settle?key=k",
            "new-thread?key=k&text=Go&project=..%2Fa", "answer?key=k&entry=e", "answer?key=k&choice=a",
            "answer?key=k&choice=a&entry=e&thread=..%2Fa",
            "snooze?key=k&thread=a", "snooze?key=k&thread=a&minutes=-5", "snooze?key=k&thread=a&until=2020-01-01T00:00:00Z",
        ] {
            #expect(try call(rest).deed == .failure(.incomplete), "\(rest)")
        }
    }

    @Test func readsWhenToWake() throws {
        guard case .snooze("a", let soon) = try act("snooze?key=k&thread=a&minutes=30") else {
            Issue.record("It isn't snoozed")
            return
        }
        #expect(abs(soon.timeIntervalSinceNow - 1800) < 60)
        #expect(
            try act("snooze?key=k&thread=a&until=2099-01-01T09:00:00Z")
                == .snooze(threadID: "a", until: Date(timeIntervalSince1970: 4_070_941_200)))
    }

    /// What's in threads is for apps, never for websites.
    @Test func tellsNoWebsiteWhatIsInThreads() throws {
        for rest in ["waiting?key=k", "read?key=k&thread=a"] {
            #expect(try call(rest).deed == .failure(.incomplete), "Nobody would hear of it")
            #expect(try call(rest + "&x-success=https%3A%2F%2Fexample.com").deed == .failure(.incomplete))
            #expect(try act(rest + "&x-success=shortcuts%3A%2F%2F") != nil)
        }
        let site = try call("settle?key=k&thread=a&x-error=https%3A%2F%2Fexample.com")
        #expect(site.failed(.refused, because: "Harbor is gone")?.absoluteString.contains("Harbor") == false)
        let app = try call("settle?key=k&thread=a&x-error=drafts%3A%2F%2F")
        #expect(app.failed(.refused, because: "Harbor is gone")?.absoluteString.contains("Harbor%20is%20gone") == true)
    }

    @Test func keepsTheKeyToItself() throws {
        let call = try call("settle?key=s3cret&thread=a&x-success=drafts%3A%2F%2F&x-error=drafts%3A%2F%2F")
        for url in [call.succeeded(with: "a"), call.failed(.noKey), call.failed(.refused, because: "No")] {
            #expect(try !#require(url).absoluteString.contains("s3cret"))
        }
    }

    @Test func knowsLinksWithAKeyInAThread() throws {
        func hasKey(_ text: String) throws -> Bool { LinkCall.hasKey(try #require(URL(string: text))) }
        #expect(try hasKey("bbvision://x-callback-url/settle?thread=a&key=k"))
        #expect(try hasKey("BBVision://X-Callback-URL/settle?thread=a&key=k"))
        #expect(try !hasKey("bbvision://x-callback-url/reply?thread=a"))
        #expect(try !hasKey("https://example.com/x-callback-url?key=k"))
    }

    @Test func leavesNothingToMisread() throws {
        let call = try call("read?key=k&thread=a&x-success=shortcuts%3A%2F%2Frun%3Fname%3DA%2520b")
        let url = try #require(call.succeeded(with: [.init(name: "text", value: "1+1 & \u{e9}\n=2")]))
        #expect(url.absoluteString == "shortcuts://run?name=A%20b&text=1%2B1%20%26%20%C3%A9%0A%3D2")
    }

    // MARK: - The key

    @Test func hasOneKeyAtATime() throws {
        let key = LinkKey(store: CredentialStore(service: "LinkActTests-\(UUID().uuidString)", isShared: false))
        defer { key.remove() }
        #expect(!key.isThere && !key.fits(nil) && !key.fits(""))
        try key.renew()
        let first = try #require(key.current)
        #expect(first.count == 43 && key.fits(first) && !key.fits(first + "a") && !key.fits(nil))
        #expect(first.wholeMatch(of: /[A-Za-z0-9_\-]+/) != nil)
        try key.renew()
        #expect(!key.fits(first))
        key.remove()
        #expect(!key.isThere && !key.fits(first))
    }

    /// On a Mac the system would put it where the share sheet can read it.
    @Test func keepsTheKeyFromTheShareSheet() {
        #expect(AppGroup.own(beside: "TEAM.com.example.app.shared") == "TEAM.com.example.app")
        #expect(AppGroup.own(beside: "group.com.example.app") == nil)
    }

    // MARK: - Doing it

    /// A server with these answers, and what it was asked.
    @MainActor
    private final class Stub {
        var answers: [String: String]
        private(set) var asked: [(what: String, body: [String: Any])] = []
        init(_ answers: [String: String]) { self.answers = answers }

        func send(_ request: ThreadBoard.Request) throws -> Data {
            let body = request.body.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
            asked.append(("\(request.method) \(request.path)", body ?? [:]))
            guard let answer = answers[asked.last!.what] else { throw ThreadBoard.RequestFailure(status: 404) }
            return Data(answer.utf8)
        }
    }

    private func values(_ items: [URLQueryItem]) -> [String: String] {
        Dictionary(items.map { ($0.name, $0.value ?? "") }) { $1 }
    }

    @Test func sendsAndBegins() async throws {
        let name = "LinkActTests-\(UUID().uuidString)"
        let settings = UserDefaults(suiteName: name)!
        defer { settings.removePersistentDomain(forName: name) }
        let stub = Stub(["POST threads/thr_a/send": "{}", "POST threads": #"{"id":"thr_b"}"#])
        #expect(values(try await LinkAct.send("Go", threadID: "thr_a").perform(stub.send)) == ["thread": "thr_a"])
        #expect(stub.asked[0].body["mode"] as? String == "queue-if-active")
        #expect(values(try await LinkAct.begin("Go", projectID: "proj_a").perform(stub.send, settings: settings)) == ["thread": "thr_b"])
        #expect(stub.asked[1].body["projectId"] as? String == "proj_a")
        #expect((stub.asked[1].body["input"] as? [[String: String]])?.first?["text"] == "Go")
        // With the agent chosen last, once there is one.
        var choices = NewThreadChoices(in: settings)
        choices.choose("demo", as: .provider, of: nil)
        choices.keep(in: settings)
        stub.answers["GET system/execution-options"] =
            #"{"providers":[{"id":"demo","available":true}],"models":[],"modelLoadError":null}"#
        stub.answers["GET projects/proj_a/default-execution-options"] = "null"
        _ = try await LinkAct.begin("Go", projectID: "proj_a").perform(stub.send, settings: settings)
        #expect(stub.asked.last?.body["providerId"] as? String == "demo")
        await #expect(throws: (any Error).self) { try await LinkAct.settle(threadID: "x").perform(stub.send) }
    }

    @Test func readsWhatAnAgentSaid() async throws {
        let stub = Stub([
            "GET threads/thr_a": #"{"id":"thr_a","status":"active"}"#, "GET threads/thr_a/output": #"{"output":"Done"}"#,
        ])
        #expect(
            values(try await LinkAct.read(threadID: "thr_a").perform(stub.send))
                == ["thread": "thr_a", "status": "active", "text": "Done"])
    }

    private func entry(_ id: String, _ kind: Attention.Entry.Kind, _ options: [String] = []) -> Attention.Entry {
        var entry = Attention.Entry(
            id: id, kind: kind, threadID: "thr_a", projectID: "p", title: "Harbor", since: .now, text: "Which?")
        entry.options = options.map { .init(value: $0, label: $0.capitalized) }
        return entry
    }

    @Test func answersOnlyWhatIsMeant() throws {
        let (one, two) = (entry("a", .question, ["light", "dark"]), entry("b", .approval, ["allow", "deny"]))
        #expect(try LinkAct.Reply(entryID: "b").entry(in: [one, two]).id == "b")
        #expect(try LinkAct.Reply(threadID: "thr_a").entry(in: [one]).id == "a")
        #expect(throws: LinkAct.Refusal.self) { try LinkAct.Reply(threadID: "thr_a").entry(in: [one, two]) }
        #expect(throws: LinkAct.Refusal.self) { try LinkAct.Reply(entryID: "b", threadID: "thr_x").entry(in: [two]) }
        #expect(throws: LinkAct.Refusal.self) { try LinkAct.Reply(entryID: "c").entry(in: [one, two]) }
    }

    @Test func givesAnAnswerThatIsOneOfThose() {
        var question = entry("a", .question, ["light", "dark"])
        #expect(LinkAct.Reply(choices: ["DARK"]).answer(to: question) == question.pick(["dark"]))
        #expect(LinkAct.Reply(choices: ["blue"]).answer(to: question) == nil)
        #expect(LinkAct.Reply(choices: ["light", "dark"]).answer(to: question) == nil)
        #expect(LinkAct.Reply(text: "Teal").answer(to: question) == nil)
        question.allowsText = true
        #expect(LinkAct.Reply(text: "Teal").answer(to: question) == question.pick([], text: "Teal"))
        // An older server lists its one question as well.
        let only = Attention.Entry.Question(
            id: "q", prompt: "Which?", multiSelect: false, allowFreeText: true, options: question.options)
        question.questions = [only]
        #expect(LinkAct.Reply(text: "Teal").answer(to: question) == question.pick([], text: "Teal"))
        #expect(
            LinkAct.Reply(choices: ["light"], text: "Teal").answer(to: question)
                == question.pick(["light"], text: "Teal"))
        #expect(LinkAct.Item(question).takesText)
        var two = question
        two.questions = [only, only]
        #expect(LinkAct.Reply(text: "Teal").answer(to: two) == nil && !LinkAct.Item(two).takesText)
        question.multiSelect = true
        #expect(LinkAct.Item(question).takesText)
        #expect(LinkAct.Reply(choices: ["light", "dark"]).answer(to: question) == question.pick(["light", "dark"]))

        let approval = entry("b", .approval, ["allow", "deny"])
        #expect(LinkAct.Reply(choices: ["allow"]).answer(to: approval)?.action == .allow)
        #expect(LinkAct.Reply(choices: ["allowAlways"]).answer(to: approval) == nil)
        // A key or password is never in a link.
        #expect(LinkAct.Reply(text: "hunter2").answer(to: entry("c", .secret)) == nil)
        #expect(LinkAct.Reply.choices(of: entry("c", .secret)).map(\.value) == ["decline"])
    }

    @Test func listsWhatWaits() throws {
        let item = LinkAct.Item(entry("a", .question, ["light"]))
        #expect(item.entry == "a" && item.thread == "thr_a" && item.kind == "question" && item.text == "Which?")
        #expect(item.choices == [.init(value: "light", label: "Light")] && !item.takesSeveral && !item.takesText)
    }
}
