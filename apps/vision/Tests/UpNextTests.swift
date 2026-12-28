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
        limit: Int = 12
    ) -> UpNext {
        var decisions = Decisions()
        decisions.snoozes = snoozed.mapValues {
            .init(until: Self.now + $0 * 3600, since: Self.now - 60)
        }
        return UpNext(
            threads: threads, decisions: decisions,
            agenda: due.map {
                Agenda.Item(id: $0.0, name: $0.0, date: Self.now + $0.2 * 3600, threadID: $0.1)
            }, at: Self.now, limit: limit)
    }

    private func names(_ next: UpNext) -> [String] {
        next.marks.map { mark in
            switch mark.kind {
            case .automation(let item): item.name
            case .waking(let sleepers): sleepers.map(\.name).joined(separator: "+")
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

    @Test func expectsAsLongAgain() {
        let now = Self.now
        #expect(Lindy.chance(since: now - 600, now: now, at: now) == 1)
        #expect(Lindy.chance(since: now - 600, now: now, at: now + 600) == 0.5)
        #expect(Lindy.chance(since: now, now: now, at: now + 3600) < 0.01)
        #expect(Lindy.end(since: now - 60, now: now) == nil)
        #expect(Lindy.end(since: now - 21 * 60, now: now) == now + 20 * 60)
        #expect(Lindy.end(since: now - 200 * 60, now: now) == now + 195 * 60)
    }

    @Test func saysHowLongInFewLetters() {
        let now = Self.now
        #expect(now.stretch(until: now) == "now")
        #expect((now - 25 * 60).stretch(until: now) == "25 min")
        #expect((now - 202 * 60).stretch(until: now) == "3:22 h")
        #expect((now - 27 * 3600).stretch(until: now) == "27 h")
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
}
