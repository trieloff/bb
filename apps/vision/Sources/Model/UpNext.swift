import Foundation

/// What goes on and what comes, on one line of time: the threads at work, the automations
/// that start an agent, and the snoozes that end.
struct UpNext: Equatable, Sendable {
    struct Run: Equatable, Identifiable, Sendable {
        let id, name: String
        let since: Date
    }

    /// Something ahead, at a time that's known.
    struct Mark: Equatable, Identifiable, Sendable {
        enum Kind: Equatable, Sendable {
            case automation(Agenda.Item)
            /// These wake one shortly after the other, the last of them at the mark's time.
            /// Most do sooner, as what they wait for happens.
            case waking([Sleeper])
        }
        let date: Date
        let kind: Kind

        var id: String {
            switch kind {
            case .automation(let item): item.id
            case .waking(let sleepers): "waking-\(sleepers.first?.id ?? "")"
            }
        }
    }

    struct Sleeper: Equatable, Identifiable, Sendable {
        let id, name: String
    }

    /// The one that has worked the longest first.
    private(set) var runs: [Run] = []
    /// The next one first.
    private(set) var marks: [Mark] = []

    var isEmpty: Bool { runs.isEmpty && marks.isEmpty }

    init(
        threads: [ThreadSummary], decisions: Decisions?, agenda: [Agenda.Item], at now: Date,
        limit: Int = 12
    ) {
        let byID = Dictionary(threads.map { ($0.id, $0) }) { first, _ in first }
        runs = threads.filter { $0.state == .running }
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

        let single =
            ahead.map { Mark(date: $0.date, kind: .automation($0)) }
            + wakes.values.map { Mark(date: $0.date, kind: .waking([$0.sleeper])) }
        marks = Array(
            Self.gathered(single.sorted { ($0.date, $0.id) < ($1.date, $1.id) }, at: now)
                .prefix(limit))
    }

    private static func head(of thread: ThreadSummary, among all: [String: ThreadSummary]) -> String {
        var head = thread
        var seen: Set = [thread.id]
        while let id = head.familyID, seen.insert(id).inserted, let above = all[id] { head = above }
        return head.id
    }

    /// Puts those that wake one after the other together, the further away the more of them.
    /// Each day has its own.
    private static func gathered(
        _ marks: [Mark], at now: Date, _ calendar: Calendar = .current
    ) -> [Mark] {
        var all: [Mark] = []
        var start = now
        for mark in marks {
            if case .waking(let new) = mark.kind, let last = all.last,
                case .waking(let old) = last.kind,
                mark.date.timeIntervalSince(start)
                    <= max(3600, 0.6 * mark.date.timeIntervalSince(now)),
                calendar.isDate(mark.date, inSameDayAs: last.date)
            {
                all[all.count - 1] = Mark(date: mark.date, kind: .waking(old + new))
            } else {
                all.append(mark)
                start = mark.date
            }
        }
        return all
    }
}

/// Lindy: what has gone on for a while will go on for about as long again. For the turns of
/// agents that's as good a guess as any that was tried, and never a good one.
enum Lindy {
    /// How likely it is that what began then and still goes on does so at `time` too.
    static func chance(since: Date, now: Date, at time: Date) -> Double {
        let past = max(1, now.timeIntervalSince(since))
        return past / (past + max(0, time.timeIntervalSince(now)))
    }

    /// When it's as likely to be over as not, in steps as coarse as the guess; nil for what
    /// has only begun.
    static func end(since: Date, now: Date) -> Date? {
        let past = now.timeIntervalSince(since)
        guard past >= 180 else { return nil }
        let step: Double = past < 3600 ? 300 : past < 4 * 3600 ? 900 : 3600
        let end = (now + past).timeIntervalSinceReferenceDate
        return Date(timeIntervalSinceReferenceDate: (end / step).rounded() * step)
    }
}
