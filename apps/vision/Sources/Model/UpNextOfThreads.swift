import Foundation

extension UpNext {
    init(
        threads: [ThreadSummary], decisions: Decisions?, agenda: [Automation],
        later: [Attention.PutOff] = [], at now: Date, limit: Int = 12
    ) {
        let byID = Dictionary(threads.map { ($0.id, $0) }) { first, _ in first }
        let runs = threads.filter { $0.state == .running }
            .map { Run(id: $0.id, name: $0.title.withoutCoordinator, since: $0.since) }
            .sorted { ($0.since, $0.id) < ($1.since, $1.id) }

        let ahead = agenda.filter { $0.date > now }
        let runTimes = Dictionary(
            ahead.compactMap { item in item.threadID.map { ($0, item.date) } }, uniquingKeysWith: min)
        let working = Set(runs.map(\.id))

        // A family wakes once, with its first.
        var wakes: [String: (date: Date, sleeper: Sleeper)] = [:]
        for thread in threads {
            guard let decisions, decisions.isSnoozed(thread, at: now),
                let until = decisions.snoozes[thread.id]?.until
            else { continue }
            let head = Self.head(of: thread, among: byID)
            guard !working.contains(head),
                ![thread.id, head].contains(where: { runTimes[$0].map { $0 <= until + 360 } ?? false }),
                wakes[head].map({ (until, thread.id) < ($0.date, $0.sleeper.id) }) ?? true
            else { continue }
            wakes[head] = (until, Sleeper(id: thread.id, name: thread.title.withoutCoordinator))
        }

        self.init(
            runs: runs, automations: ahead, sleepers: Array(wakes.values),
            later: later.filter { $0.until > now }, at: now, limit: limit)
    }

    private static func head(of thread: ThreadSummary, among all: [String: ThreadSummary]) -> String {
        var head = thread
        var seen: Set = [thread.id]
        while let id = head.familyID, seen.insert(id).inserted, let above = all[id] { head = above }
        return head.id
    }
}
