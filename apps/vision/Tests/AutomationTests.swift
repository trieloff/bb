import Foundation
import Testing

@testable import BBVision

/// Which automations a thread's page has, how they stand and what the plugin is asked.
struct AutomationTests {
    private static let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func one(
        _ id: String, isOn: Bool = true, once: Double? = nil, next: Double? = nil, daysAgo: Double = 0,
        outcome: Automation.Outcome? = nil, error: String? = nil, problem: Automation.Problem? = nil,
        project: String = "p", thread: String? = nil, maker: String? = nil
    ) -> Automation {
        Automation(
            id: id, projectID: project, name: id, isOn: isOn,
            trigger: once.map { .once(Self.now + $0) } ?? .schedule(cron: "0 8 * * *", timeZone: "UTC"),
            threadID: thread, makerID: maker, next: next.map { Self.now + $0 }, outcome: outcome, error: error,
            changedAt: Self.now - daysAgo * 86400, problem: problem)
    }

    @Test func putsBrokenOnesFirstAndOldOnesAway() {
        let list = AutomationList(
            [
                one("late", next: 900), one("soon", next: 60),
                one("paused", isOn: false, daysAgo: 2), one("just paused", isOn: false, daysAgo: 1),
                one("forgotten", isOn: false, daysAgo: 20),
                one("failed", next: 30, outcome: .failed, error: "No"),
                one("failed long ago", isOn: false, daysAgo: 20, outcome: .failed, error: "No"),
                one("unreadable", isOn: false, daysAgo: 20, problem: .isUnreadable),
                one("tries again", next: 300, outcome: .running, error: "No"),
                one("done", isOn: false, once: -60, outcome: .succeeded),
                one("missed", isOn: false, once: -60),
                one("put off", isOn: false, once: 60),
            ], at: Self.now)
        #expect(list.broken.map(\.id) == ["failed", "unreadable"])
        #expect(list.ahead.map(\.id) == ["tries again", "soon", "late"])
        #expect(list.paused.map(\.id) == ["put off", "just paused", "paused"])
        #expect(list.older.map(\.id) == ["failed long ago", "forgotten"])
        #expect(list.count == 8 && list.next == Self.now + 30)
        #expect(!AutomationList([one("paused", isOn: false, daysAgo: 20)], at: Self.now).isEmpty)
    }

    @Test func turnsOnOnlyWhatIsStillToCome() {
        #expect(one("a", isOn: false).canTurn(at: Self.now))
        #expect(one("a", isOn: false, once: 60).canTurn(at: Self.now))
        #expect(!one("a", isOn: false, once: -60, error: "No").canTurn(at: Self.now))
        #expect(!one("a", problem: .lacksPrompt).canTurn(at: Self.now))
    }

    @Test func hasACoordinatorsOwnAndItsProjects() {
        let scope = AutomationScope(
            threadID: "c", projectIDs: ["p"],
            coordinators: ["c": ["c"], "worker": ["c"], "other": ["other"], "its worker": ["other"]])
        #expect(scope.has(one("a", project: "q", thread: "c")))
        #expect(scope.has(one("a", project: "q", thread: "worker")))
        #expect(scope.has(one("a", project: "q", maker: "worker")))
        #expect(scope.has(one("a", thread: "gone")) && scope.has(one("a")))
        #expect(!scope.has(one("a", project: "q")))
        // Two coordinators can look after one project.
        #expect(!scope.has(one("a", thread: "its worker")) && !scope.has(one("a", maker: "other")))
        #expect(scope.has(one("a", thread: "c", maker: "other")))

        let ordinary = AutomationScope(threadID: "t")
        #expect(ordinary.has(one("a", thread: "t")) && !ordinary.has(one("a", maker: "t")))
    }

    @Test func readsWhatThePluginSays() throws {
        let rows = """
            {"ok":true,"result":[
              {"id":"a","projectId":"p","name":"Triage","enabled":false,
               "trigger":{"triggerType":"schedule","cron":"15 8 * * 1-5","timezone":"Europe/Berlin"},
               "execution":{"mode":"agent","prompt":"Look","targetThreadId":"t"},"createdByThreadId":"m",
               "nextRunAt":null,"lastRunAt":2000,"lastRunStatus":"failed","lastError":"No","updatedAt":3000},
              {"id":"b","projectId":"p","name":"Odd","problem":"something-new","trigger":{"triggerType":"moon"},
               "lastRunStatus":"dreaming"}]}
            """
        let all = try PluginAnswer.result([Automation].self, Data(rows.utf8))
        let first = try #require(all.first)
        #expect(first.trigger == .schedule(cron: "15 8 * * 1-5", timeZone: "Europe/Berlin"))
        #expect(first.threadID == "t" && first.makerID == "m" && first.outcome == .failed && first.isBroken)
        #expect(first.changedAt == Date(timeIntervalSince1970: 3) && first.next == nil)
        #expect(all.last?.problem == .isUnreadable && all.last?.trigger == nil)
    }

    /// The plugin refuses a field it doesn't know, and one that's null.
    @Test func asksOnlyForWhatChanges() throws {
        func body(_ deed: AutomationDeed) throws -> [String: Any] {
            let call = AutomationCall.request(deed, one("a"))
            return try #require(try JSONSerialization.jsonObject(with: call.body ?? Data()) as? [String: Any])
        }
        #expect(try Set(body(.turn(true)).keys) == ["projectId", "automationId"])
        #expect(AutomationCall.request(.turn(false), one("a")).path.hasSuffix("/rpc/automations_pause"))
        let change = AutomationChange(trigger: .once(Self.now), agent: .init(prompt: "Look"))
        let input = try body(.change(change))
        #expect(Set(input.keys) == ["projectId", "automationId", "trigger", "agent"])
        #expect((input["trigger"] as? [String: Any])?["runAt"] as? Int == 1_800_000_000_000)
        #expect(input["agent"] as? [String: String] == ["prompt": "Look"])
        #expect(AutomationCall.overview.body == Data("null".utf8))
        let more = AutomationCall.runs(of: one("a"), after: nil)
        #expect(!String(decoding: more.body ?? Data(), as: UTF8.self).contains("cursor"))
    }

    @Test(arguments: [
        ("*/10 * * * *", "Every 10 minutes"), ("* * * * *", "Every minute"), ("0 * * * *", "Every hour"),
        ("13 * * * *", "Every hour, :13"), ("20 */2 * * *", "Every 2 hours, :20"), ("30 14 * * *", "Daily, 14:30"),
        ("15 18 * * 1-5", "Weekdays, 18:15"), ("0 19 * * 0", "Sonntag, 19:00"),
    ])
    func saysAndKeepsAUsualSchedule(cron: String, words: String) {
        #expect(Cadence(cron: cron).words(Locale(identifier: "de_DE")) == words)
        #expect(Cadence(cron: cron).cron == cron)
        #expect(CadenceDraft(cron: cron).cadence.cron == cron)
    }

    @Test(arguments: ["7,37 * * * *", "*/5 7-21 * * 1-5", "0 9 1 * *", "0 9 * * 1,3", "*/0 * * * *", "61 * * * *"])
    func leavesOthersAsTheyAre(cron: String) {
        #expect(Cadence(cron: cron) == .other(cron))
        #expect(CadenceDraft(cron: cron).cadence.cron == cron)
    }

    @Test func keepsTheTimeThatWasChosen() {
        var time = Cadence.Time(hour: 23, minute: 59)
        time.date += 120
        #expect(time == .init(hour: 0, minute: 1))
    }

    @Test func namesThePlaceOnlyWhereClocksDiffer() throws {
        let trigger = Automation.Trigger.schedule(cron: "7,37 8 * * *", timeZone: "America/New_York")
        let berlin = try #require(TimeZone(identifier: "Europe/Berlin"))
        let here = try #require(TimeZone(identifier: "America/New_York"))
        #expect(trigger.words(at: Self.now, here: berlin) == "7,37 8 * * * (New York)")
        #expect(trigger.words(at: Self.now, here: here) == "7,37 8 * * *")
    }
}

/// The automations the app keeps, and what becomes of them when one is changed.
@MainActor
struct AgendaTests {
    private final class Plugin {
        var isOn = true
        var refusal: String?
        /// When it runs next.
        var next: Double?
        var calls: [String] = []
        /// What each list was asked for.
        var lists: [String] = []
        var isAway = false
        /// What bb-decisions says, as JSON; nil without the plugin.
        var upNext: String?

        func answer(_ request: ThreadBoard.Request) throws -> Data {
            let method = String(request.path.split { "_/".contains($0) }.last ?? "")
            calls.append(method)
            if isAway { throw URLError(.networkConnectionLost) }
            if method == "list" {
                let input = try JSONDecoder().decode([String: String].self, from: request.body ?? Data())
                lists += input.values
            }
            let row = #"{"id":"a","projectId":"p","name":"Look","enabled":\#(isOn),"execution":{"mode":"agent"},"trigger":{"triggerType":"schedule","cron":"0 8 * * *","timezone":"UTC"},"nextRunAt":\#(next.map { String(Int($0)) } ?? "null"),"updatedAt":\#(calls.count)}"#
            switch method {
            case "listUpNext":
                guard let upNext else { throw ThreadBoard.RequestFailure(status: 404) }
                return Data(#"{"result":\#(upNext)}"#.utf8)
            case "overview":
                return Data(#"{"result":{"automations":[{"automation":\#(row),"project":{"id":"p","name":"Shop"}}]}}"#.utf8)
            case "list": return Data(#"{"result":[\#(row)]}"#.utf8)
            default:
                if let refusal { throw ThreadBoard.RequestFailure(status: 500, detail: refusal) }
                if method == "pause" { isOn = false }
                return Data(#"{"result":{}}"#.utf8)
            }
        }
    }

    @Test func showsWhatBecameOfAChange() async throws {
        let (agenda, plugin) = (Agenda(), Plugin())
        agenda.attach(sending: plugin.answer)
        await agenda.read()
        let one = try #require(agenda.all.first)
        #expect(await agenda.perform(.turn(false), on: one) == nil)
        #expect(agenda.all.map(\.isOn) == [false] && agenda.busy.isEmpty)

        plugin.refusal = "One-shot run time must be in the future"
        #expect(await agenda.perform(.turn(true), on: one) == plugin.refusal)
        #expect(agenda.busy.isEmpty)
        #expect(plugin.calls == ["listUpNext", "overview", "pause", "list", "resume", "list"])
    }

    /// All there ever was is megabytes on a bb with many of them.
    @Test func asksOnlyForWhatAPageShows() async {
        let (agenda, plugin) = (Agenda(), Plugin())
        agenda.attach(sending: plugin.answer)
        await agenda.read(AutomationScope(threadID: "t"))
        #expect(plugin.lists == ["t"])
        plugin.lists = []
        let scope = AutomationScope(threadID: "c", projectIDs: ["p", "q"], workerProjectIDs: ["q", "r"])
        await agenda.read(scope)
        #expect(plugin.lists == ["p", "q", "r", "c"])
        #expect(!plugin.calls.contains("overview"))
    }

    // MARK: - What's next in all threads

    private func upNext(_ rows: String, omitted: Int = 0) -> String {
        #"{"automations":[\#(rows)],"omitted":{"automations":\#(omitted)}}"#
    }
    private let row = #"{"id":"n","name":"Water","at":"2100-01-15T08:00:00.000Z","threadId":null,"projectName":"Garden"}"#

    @Test func takesWhatIsNextFromDecisions() async {
        let (agenda, plugin) = (Agenda(), Plugin())
        plugin.upNext = upNext(row)
        agenda.attach(sending: plugin.answer)
        await agenda.read()
        await agenda.read()
        #expect(plugin.calls == ["listUpNext"])
        let date = Date(timeIntervalSince1970: 4_103_683_200)
        #expect(agenda.items == [.init(id: "n", name: "Water", date: date, projectName: "Garden")])
        // A page's own don't take their place.
        await agenda.read(AutomationScope(threadID: "t"))
        #expect(agenda.items.map(\.id) == ["n"] && agenda.all.map(\.id) == ["a"])
    }

    @Test(arguments: [
        nil, #"{"automations":[{"id":"n","name":"Water","at":"2100-01-15T08:00:00.000Z","threadId":null}]}"#, "{}7",
    ])
    func readsAllWithoutDecisionsOrWithAnOlderOne(answer: String?) async {
        let (agenda, plugin) = (Agenda(), Plugin())
        plugin.upNext = answer
        agenda.attach(sending: plugin.answer)
        await agenda.read()
        await agenda.read()
        #expect(plugin.calls == ["listUpNext", "overview"])
        #expect(agenda.all.map(\.id) == ["a"])
    }

    /// Out of reach for a moment is no reason to ask for megabytes.
    @Test func keepsWhatIsNextWhileItCannotBeRead() async {
        let (agenda, plugin) = (Agenda(), Plugin())
        plugin.upNext = upNext("")
        agenda.attach(sending: plugin.answer)
        plugin.isAway = true
        await agenda.read()
        plugin.isAway = false
        plugin.upNext = #"{"automations":null,"omitted":{"automations":null}}"#
        await agenda.read()
        plugin.upNext = upNext(row)
        await agenda.read()
        #expect(plugin.calls == ["listUpNext", "listUpNext", "listUpNext"])
        #expect(agenda.items.map(\.id) == ["n"])
    }

    /// It names twelve. With one of them over there's room for the next.
    @Test func asksSoonerWhenItRunsShortOrOneWasChanged() async throws {
        let (agenda, plugin) = (Agenda(), Plugin())
        let past = row.replacing("2100", with: "2001")
        plugin.upNext = upNext(past)
        agenda.attach(sending: plugin.answer)
        await agenda.read()
        await agenda.read()
        #expect(plugin.calls.count == 1, "It has no more")
        agenda.attach(sending: plugin.answer)
        plugin.upNext = upNext(past, omitted: 3)
        await agenda.read()
        plugin.upNext = upNext(row)
        await agenda.read()
        await agenda.read()
        #expect(plugin.calls.count == 3)

        plugin.next = 4_000_000_000_000
        await agenda.read(AutomationScope(threadID: "t"))
        await agenda.read()
        let changes = agenda.changes
        plugin.calls = []
        #expect(await agenda.perform(.turn(false), on: try #require(agenda.all.first)) == nil)
        #expect(agenda.changes == changes + 1)
        await agenda.read()
        #expect(plugin.calls == ["pause", "list", "listUpNext"])
    }

    /// The details, the list and one that's opened follow the same ones.
    @Test func asksAgainOnlyForWhatHasNews() async {
        let (agenda, plugin) = (Agenda(), Plugin())
        agenda.attach(sending: plugin.answer)
        let scope = AutomationScope(threadID: "c", projectIDs: ["p", "q"])
        func asked(anew: Bool = false) async -> [String] {
            plugin.lists = []
            async let first: Void = agenda.read(scope, anew: anew)
            async let second: Void = agenda.read(scope)
            _ = await (first, second)
            return plugin.lists.sorted()
        }
        #expect(await asked() == ["c", "p", "q"])
        #expect(await asked() == [])
        agenda.hear(
            #"{"type":"plugin-signal","pluginId":"automations","channel":"automations","payload":{"projectId":"q"}}"#)
        #expect(await asked() == ["c", "q"])
        agenda.reconnect()
        #expect(await asked() == ["c", "p", "q"])
        #expect(await asked(anew: true) == ["c", "p", "q"])

        agenda.reconnect()
        plugin.isAway = true
        #expect(await asked() == [])
        plugin.isAway = false
        #expect(await asked() == ["c", "p", "q"], "A list that didn't come isn't asked for again")
    }

    /// A second one was dropped, and the sheet closed as if it had been saved.
    @Test func doesOneAfterTheOther() async throws {
        let (agenda, plugin) = (Agenda(), Plugin())
        agenda.attach(sending: plugin.answer)
        let one = Automation(id: "a", projectID: "p", name: "Look")
        async let first = agenda.perform(.turn(false), on: one)
        async let second = agenda.perform(.change(.init(name: "See")), on: one)
        #expect(await (first, second) == (nil, nil))
        #expect(Set(plugin.calls).isSuperset(of: ["pause", "update"]) && agenda.busy.isEmpty)
        agenda.attach(sending: nil)
        #expect(await agenda.perform(.run, on: one) != nil)
    }

    /// The plugin only says how a run ended that a person began.
    @Test func runsUntilTheServerHasNews() async throws {
        let (agenda, plugin) = (Agenda(), Plugin())
        agenda.attach(sending: plugin.answer)
        let before = Automation(id: "a", projectID: "p", name: "Look")
        #expect(await agenda.perform(.run, on: before) == nil)
        #expect(agenda.isRunning(before))
        #expect(!agenda.isRunning(try #require(agenda.all.first)))
    }

    @Test func hearsOnlyOfAutomations() {
        let agenda = Agenda()
        agenda.hear(
            #"{"type":"plugin-signal","pluginId":"automations","channel":"automations","payload":{"projectId":"p","kind":"automations-changed"}}"#)
        agenda.hear(#"{"type":"plugin-signal","pluginId":"decisions","channel":"automations","payload":{"projectId":"p"}}"#)
        agenda.hear(#"{"type":"changed","entity":"thread","id":"automations"}"#)
        #expect(agenda.news == ["p": 1])
    }
}
