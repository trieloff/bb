import Foundation
import Testing

@testable import BBVision

struct UpNextTests {
    private static let now = Calendar.current.startOfDay(for: Date(timeIntervalSince1970: 1_800_000_000))
        + 10 * 3600

    private func thread(
        _ id: String, _ state: ThreadSummary.State = .idle, under parent: String? = nil,
        since hours: Double = 1
    ) -> ThreadSummary {
        let date = Self.now - hours * 3600
        return ThreadSummary(
            id: id, projectID: "a", projectName: "A", title: id, state: state, isUnread: false,
            isPinned: false, updatedAt: date, parentID: parent, createdAt: date, attentionAt: date,
            statusChangedAt: date)
    }

    private func next(
        _ threads: [ThreadSummary], snoozed: [String: Double] = [:], due: [(String, String?, Double)] = [],
        later: [Attention.PutOff] = [], limit: Int = 12
    ) -> UpNext {
        var decisions = Decisions()
        decisions.snoozes = snoozed.mapValues {
            .init(until: Self.now + $0 * 3600, since: Self.now - 60)
        }
        return UpNext(
            threads: threads, decisions: decisions,
            agenda: due.map {
                Agenda.Item(id: $0.0, name: $0.0, date: Self.now + $0.2 * 3600, threadID: $0.1)
            }, later: later, at: Self.now, limit: limit)
    }

    private func names(_ next: UpNext) -> [String] {
        next.marks.map { mark in
            switch mark.kind {
            case .automation(let item): item.name
            case .waking(let sleepers): sleepers.map(\.name).joined(separator: "+")
            case .returning(let things): things.map(\.entry.text).joined(separator: "&")
            }
        }
    }

    @Test func hasTheLongestAtWorkFirst() {
        let next = next([thread("new", .running, since: 0.1), thread("idle"), thread("old", .running, since: 3)])
        #expect(next.runs.map(\.id) == ["old", "new"])
        #expect(next.marks.isEmpty)
    }

    @Test func putsThoseTogetherThatWakeTogether() {
        let threads = ["a", "b", "c", "d"].map { thread($0) }
        let next = next(
            threads, snoozed: ["a": 1, "b": 1.5, "c": 6, "d": 30], due: [("run", nil, 3), ("over", nil, -1)])
        #expect(names(next) == ["a+b", "run", "c", "d"])
        // The last of them is awake by then.
        #expect(next.marks[0].date == Self.now + 1.5 * 3600)
    }

    @Test func keepsTheDaysApart() {
        let next = next([thread("a"), thread("b")], snoozed: ["a": 13, "b": 15])
        #expect(names(next) == ["a", "b"])
    }

    @Test func saysAFamilyWakesOnce() {
        let threads = [thread("head"), thread("one", under: "head"), thread("two", under: "head")]
        #expect(names(next(threads, snoozed: ["head": 5, "one": 2, "two": 3])) == ["one"])
    }

    /// An automation says more than the end of a snooze, and who works is awake.
    @Test func leavesOutWhoWakesForAnotherReason() {
        let threads = [thread("due"), thread("later"), thread("busy", .running), thread("child", under: "busy")]
        let next = next(
            threads, snoozed: ["due": 2, "later": 2, "busy": 2, "child": 2],
            due: [("run", "due", 2.05), ("late run", "later", 9)])
        #expect(names(next) == ["later", "run", "late run"])
    }

    @Test func endsAfterSoMany() {
        #expect(names(next([], due: [("a", nil, 1), ("b", nil, 2), ("c", nil, 3)], limit: 2)) == ["a", "b"])
    }

    private func putOff(
        _ text: String, _ kind: Attention.Entry.Kind = .loose, for hours: Double
    ) -> Attention.PutOff {
        .init(
            entry: .init(
                id: text, kind: kind, threadID: "t", projectID: "a", title: "T", since: Self.now - 60, text: text),
            until: Self.now + hours * 3600)
    }

    @Test func saysWhenSingleThingsComeBack() {
        let next = next(
            [thread("a"), thread("b")], snoozed: ["a": 1, "b": 1.5], due: [("run", nil, 3)],
            later: [
                putOff("tick", for: 2), putOff("ask", .question, for: 2.001), putOff("other", for: 4),
                putOff("back", for: -1),
            ])
        // Together if it's the same time, with what's asked first. Snoozes of threads are lines of their own.
        #expect(names(next) == ["a+b", "ask&tick", "run", "other"])
    }

    /// Nothing else on the page has the time they come back at.
    @Test func leavesNoSingleThingOut() {
        let due: [(String, String?, Double)] = [("a", nil, 1), ("b", nil, 2), ("c", nil, 3)]
        #expect(names(next([], due: due, later: [putOff("late", for: 9)], limit: 2)) == ["a", "b", "late"])
    }

    @Test func expectsAsLongAgain() {
        let now = Self.now
        #expect(Lindy.chance(since: now - 600, now: now, at: now) == 1)
        #expect(Lindy.chance(since: now - 600, now: now, at: now + 600) == 0.5)
        #expect(Lindy.chance(since: now, now: now, at: now + 3600) < 0.01)
        #expect(Lindy.end(since: now - 60, now: now) == nil)
        #expect(Lindy.end(since: now - 21 * 60, now: now) == now + 20 * 60)
        #expect(Lindy.end(since: now - 200 * 60, now: now) == now + 195 * 60)
    }

    @Test func readsOnlyWhatStartsAnAgent() throws {
        let rows = """
            {"ok":true,"result":{"automations":[
              {"project":{"id":"p","name":"Shop"},"automation":{"id":"b","name":"Late","enabled":true,
                "nextRunAt":3000,"execution":{"mode":"agent","targetThreadId":"t"}}},
              {"project":{"id":"p","name":"Shop"},"automation":{"id":"a","name":"Soon","enabled":true,
                "nextRunAt":2000,"execution":{"mode":"agent"}}},
              {"project":{"id":"p","name":"Shop"},"automation":{"id":"s","name":"Script","enabled":true,
                "nextRunAt":1000,"execution":{"mode":"script"}}},
              {"project":{"id":"p","name":"Shop"},"automation":{"id":"o","name":"Off","enabled":false,
                "nextRunAt":null,"execution":{"mode":"agent"}}},
              {"project":{"id":"p","name":"Shop"},"automation":{"id":"x","projectId":"p","name":"Broken",
                "problem":"invalid-stored-data"}}]}}
            """
        let items = try Agenda.items(Data(rows.utf8))
        #expect(items.map(\.name) == ["Soon", "Late"])
        #expect(items.map(\.threadID) == [nil, "t"])
        #expect(items.first?.projectName == "Shop")
    }

    // MARK: - The plugin's cases

    /// bb-decisions says the same for a widget, and is tested with the same file.
    @Test func saysWhatThePluginSaysForAWidget() throws {
        typealias Object = [String: Any]
        let url = AppFiles.folder.appending(path: "Tests/up-next-cases.json")
        let file = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? Object)
        let now = try Date(
            #require(file["now"] as? String), strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true))

        /// With times where the file has minutes from now.
        func timed(_ value: Any, _ key: String = "") -> Any {
            if let object = value as? Object {
                return Object(uniqueKeysWithValues: object.map { ($0, timed($1, $0)) })
            }
            if let list = value as? [Any] { return list.map { timed($0) } }
            guard let minutes = value as? Double, key.hasSuffix("At") || key.hasSuffix("Until") else {
                return value
            }
            return now.timeIntervalSince1970 * 1000 + minutes * 60_000
        }
        func answer(_ result: Object) throws -> Data {
            try JSONSerialization.data(withJSONObject: ["ok": true, "result": result])
        }
        func minutes(_ date: Date?) -> Any {
            date.map { ($0.timeIntervalSince(now) / 60).rounded() } ?? NSNull()
        }

        let cases = try #require(file["cases"] as? [Object])
        #expect(!cases.isEmpty)
        for one in cases {
            let name = one["name"] as? String ?? ""
            let usual = try #require(file["threadDefaults"] as? Object)
            let threads = try #require(one["threads"] as? [Object]).map { given in
                let row = timed(usual.merging(["title": given["id"] ?? ""]) { $1 }.merging(given) { $1 })
                return try JSONDecoder().decode(
                    SidebarBootstrap.Thread.self, from: JSONSerialization.data(withJSONObject: row)
                ).summary(projectName: "Garden", at: now)
            }
            var decisions = Decisions()
            decisions.snoozes = try DecisionsAnswer.snoozes(answer(["rows": timed(one["snoozes"] ?? [])]))
            for id in one["coordinators"] as? [String] ?? [] {
                decisions.coordinators[id] = Coordinator(id: id, headline: nil, openQuestions: 0, openThreads: 0)
            }
            let agenda = try Agenda.items(answer(["automations": timed(one["automations"] ?? [])]))
            let next = UpNext(threads: threads, decisions: decisions, agenda: agenda, at: now)
            let lists = ThreadLists(threads: threads, decisions: decisions, attention: nil, at: now)
            var automations: [Object] = []
            var snoozes: [Object] = []
            for mark in next.marks {
                switch mark.kind {
                case .automation(let item):
                    automations.append(
                        ["id": item.id, "at": minutes(item.date), "threadId": item.threadID ?? NSNull()])
                case .waking(let sleepers):
                    snoozes += sleepers.map {
                        ["threadId": $0.id, "until": minutes(decisions.snoozes[$0.id]?.until)]
                    }
                case .returning: Issue.record("Nothing was put off alone")
                }
            }
            let said: Object = [
                "running": next.runs.map {
                    [
                        "threadId": $0.id, "since": minutes($0.since),
                        "expectedEnd": minutes(Lindy.end(since: $0.since, now: now)),
                    ] as Object
                },
                "automations": automations, "snoozes": snoozes, "unread": lists.unread.count,
            ]
            #expect((said as NSDictionary).isEqual(one["expected"]), "\(name): \(said)")
        }
    }
}
