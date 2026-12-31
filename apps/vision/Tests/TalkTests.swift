import Foundation
import Testing

@testable import BBVision

/// Runs talk.js with a pretend plugin.
@MainActor
struct TalkScriptTests {
    private static let plugin = """
        <script>
        var log = [];
        var call = {
          state: "listening", muted: false, reason: null, needsSettings: false, hangsUpAt: null,
          provider: "Pretend", spend: null, subject: { threadId: "t", entryId: null },
          lines: [{ id: "1", role: "agent", text: "Hello", ok: true }], answers: [],
        };
        var controls = { version: 1,
          start: ({ device }) => log.push("start " + device),
          setMuted: (muted) => log.push("muted " + muted),
          voices: async () => ({ provider: "p", chosen: "a", voices: [] }) };
        var detach = bb.native.voice.attach(controls);
        bb.native.voice.update(call);
        </script>
        """

    private func page() async throws -> (ScriptedPage, PageTalk) {
        (try await ScriptedPage(Self.plugin, scripts: "talk"), PageTalk())
    }

    private func reports(_ page: ScriptedPage) -> [TalkReport?] {
        page.messages.compactMap { if case .talk(let report) = $0 { report } else { nil } }
    }

    @Test func beginsOnceThePageCanAndOpensAllOfIt() async throws {
        let talk = PageTalk()
        var asked = 0
        var told: [String] = []
        var options: [String: String]?
        talk.ask = { _ in
            asked += 1
            return asked > 2
        }
        talk.page = { function, arguments in
            told.append(function)
            options = arguments.first as? [String: String]
        }
        #expect(await talk.begin())
        #expect(asked == 3 && told == ["start"])
        #expect(options == ["device": Device.current.rawValue])
        let page = try await page().0
        try await page.wait { !reports(page).isEmpty }
        reports(page).forEach(talk.receive)
        #expect(talk.isFull)
        // During one, it only opens it.
        talk.isFull = false
        #expect(await talk.begin())
        #expect(talk.isFull && told == ["start"])
        #expect(try await page.run("result = window.__bbVisionTalk.isReady()") == "true")
        #expect(try await page.run("detach(); result = window.__bbVisionTalk.isReady()") == "false")
    }

    @Test func reportsTheCallAndThenOnlyTheLinesThatChanged() async throws {
        let (page, talk) = try await page()
        try await page.wait { !reports(page).isEmpty }
        try await page.run(
            """
            var second = { id: "2", role: "user", text: "Ta", ok: true };
            call = { ...call, lines: [...call.lines, second] };
            bb.native.voice.update(call);
            """)
        try await page.run(
            """
            call = { ...call, state: "speaking", lines: [call.lines[0], { ...second, text: "Take it" }] };
            bb.native.voice.update(call);
            """)
        try await page.run(
            """
            call = { ...call, lines: [call.lines[1], { id: "3", role: "agent", text: "Done", ok: true }] };
            bb.native.voice.update(call);
            """)
        try await page.wait { reports(page).count == 4 }
        let sent = reports(page).compactMap { $0 }
        #expect(sent.map(\.lines.added.count) == [1, 1, 1, 1])
        #expect(sent.map(\.lines.dropped) == [0, 0, 0, 1])
        sent.forEach { talk.receive($0) }
        #expect(talk.call?.lines.map(\.text) == ["Take it", "Done"])
        #expect(talk.call?.state == .speaking)
    }

    @Test func passesCommandsOn() async throws {
        let (page, _) = try await page()
        try await page.run(
            """
            __bbVisionTalk.start({ device: "ipad" });
            __bbVisionTalk.setMuted(true);
            __bbVisionTalk.undo("x");
            __bbVisionTalk.voices().then((voices) => { window.result = log + voices; });
            """)
        var answer: String?
        _ = try await soon {
            answer = try await page.run("")
            return answer?.contains("provider") == true
        }
        #expect(answer == #"start ipad,muted true{"provider":"p","chosen":"a","voices":[]}"#)
    }

    @Test func saysThatThePluginWentAway() async throws {
        let (page, talk) = try await page()
        try await page.run("detach();")
        try await page.wait { page.messages.contains(.talk(nil)) }
        reports(page).forEach { talk.receive($0) }
        #expect(talk.shown == nil)
    }

    @Test func passesEachWaveOnUntilItsSilent() async throws {
        let (page, _) = try await page()
        try await page.run(
            """
            bb.native.voice.setLevels({ input: 0.3, output: 0, wave: [0.5, -0.254, 7] });
            bb.native.voice.setLevels({ input: 0.3, output: 0, wave: new Float32Array([0, 0.25]) });
            for (var i = 0; i < 5; i += 1) bb.native.voice.setLevels({ input: 0, output: 0, wave: [0, 0] });
            """)
        func waves() -> [[Double]] {
            page.messages.compactMap { if case .talkLevels(let levels) = $0 { levels.wave } else { nil } }
        }
        try await page.wait { waves().count >= 3 }
        #expect(waves() == [[0.5, -0.25, 1], [0, 0.25], [0, 0]])
    }

    @Test func reportsLevelsNowAndThen() async throws {
        let (page, _) = try await page()
        try await page.run(
            """
            bb.native.voice.setLevels({ input: 0.31, output: 0 });
            bb.native.voice.setLevels({ input: 0.9, output: 0 });
            """)
        try await page.wait { page.messages.contains(.talkLevels(.init(input: 0.3))) }
        let count = page.messages.count { if case .talkLevels = $0 { true } else { false } }
        #expect(count == 1)
    }
}

@MainActor
struct TalkCallTests {
    private func report(_ changes: String = "") throws -> TalkReport {
        var fields: [String: Any] = [
            "state": "listening", "muted": false, "needsSettings": false, "answers": [],
            "lines": ["dropped": 0, "kept": 0, "added": []] as [String: Any],
        ]
        let more = try JSONSerialization.jsonObject(with: Data("{\(changes)}".utf8))
        fields.merge(try #require(more as? [String: Any])) { $1 }
        return try JSONDecoder().decode(
            TalkReport.self, from: JSONSerialization.data(withJSONObject: fields))
    }

    @Test func countsTimeAndPriceOnWhileConnected() throws {
        let spend = #""spend":{"at":0,"seconds":134,"cost":0.11,"perMinute":0.06,"weekBefore":1.79}"#
        let call = try report(spend).call
        let later = Date(timeIntervalSince1970: 60)
        #expect(call.spend?.time(at: call.clock(at: later)) == "3:14")
        #expect(call.spend?.price(at: call.clock(at: later), in: Locale(identifier: "en_US"))
                == "$0.17, this week $1.96")
        let waiting = try report(spend + #","state":"reconnecting""#).call
        #expect(waiting.spend?.time(at: waiting.clock(at: later)) == "2:14")
    }

    @Test func saysWhyNothingIsSaid() throws {
        let start = Date(timeIntervalSince1970: 0)
        #expect(try report(#""hangsUpAt":230000"#).call.brief(at: start) == "Hangs up in 4 min")
        #expect(try report(#""hangsUpAt":30000"#).call.brief(at: start) == "Hangs up in 30 s")
        #expect(try report(#""muted":true"#).call.brief(at: start) == "Muted")
        // The orb says that beside them.
        #expect(try report(#""muted":true"#).call.words(at: start) == "")
        #expect(try report(#""state":"connecting""#).call.brief(at: start) == "Connecting…")
    }

    @Test func keepsShowingACallOfANewerPlugin() throws {
        #expect(try report(#""state":"daydreaming""#).call.isLive)
        #expect(PageMessage(json: #"{"type":"talk","talk":{"state":"speaking"}}"#) == nil)
        #expect(PageMessage(json: #"{"type":"talk","talk":null}"#) == .talk(nil))
    }

    @Test func findsWhatTheTalkIsAbout() throws {
        func entry(_ id: String, _ thread: String) -> Attention.Entry {
            .init(
                id: id, kind: .question, threadID: thread, projectID: "p", title: "Harbor",
                since: .distantPast, text: "?")
        }
        let attention = Attention(entries: [entry("a", "one"), entry("b", "two")])
        func subject(_ json: String) throws -> TalkCall { try report(#""subject":"# + json).call }
        #expect(try subject(#"{"threadId":"one","entryId":"b"}"#).entry(in: attention)?.id == "b")
        #expect(try subject(#"{"threadId":"two","entryId":null}"#).entry(in: attention)?.id == "b")
        // One that was just answered isn't another of the same thread.
        #expect(try subject(#"{"threadId":"one","entryId":"c"}"#).entry(in: attention) == nil)
        #expect(try report().call.entry(in: attention) == nil)
    }

    @Test func tellsTheAppWhenTheVoiceAnswers() throws {
        let talk = PageTalk()
        var count = 0
        talk.onAnswer = { count += 1 }
        talk.receive(try report())
        let answer = #""answers":[{"id":"1","entryId":"a","label":"Teal","to":"Harbor","undoUntil":1}]"#
        talk.receive(try report(answer))
        talk.receive(try report(answer))
        #expect(count == 1)
        talk.receive(try report())
        #expect(count == 2)
    }

    @Test func closesTheFullViewWithTheCall() throws {
        let talk = PageTalk()
        talk.receive(try report())
        talk.isFull = true
        talk.receive(try report(#""state":"failed","reason":"No key""#))
        #expect(!talk.isFull && talk.shown?.reason == "No key")
        talk.receive(try report(#""state":"idle""#))
        #expect(talk.shown == nil)
    }
}

/// What's on the talk's card opens in the main window, which may be at another server or closed.
@MainActor
struct TalkCardTests {
    @Test func asksTheMainWindowForTheThreadAtItsOwnServer() throws {
        let suite = "TalkCardTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let servers = ["here", "there"].map {
            ServerProfile(
                id: $0, label: $0, serverURL: URL(string: "http://\($0).example.test")!, mode: .direct)
        }
        defaults.set(try JSONEncoder().encode(servers), forKey: "servers")
        let model = AppModel(defaults: defaults, credentials: CredentialStore(service: suite))
        #expect(model.activeProfileID == "here")
        model.request("thr_boat", at: "there", showsCard: true)
        #expect(model.activeProfileID == "there")
        let page = try #require(model.requestedPage)
        #expect(ThreadReference(profileID: "there", path: page.path)?.threadID == "thr_boat")
        #expect(page.showsCard)
    }
}
