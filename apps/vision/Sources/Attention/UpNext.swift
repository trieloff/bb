import Foundation

/// What goes on and what comes, on one line of time: the threads at work, the automations
/// that start an agent, the snoozes that end, and the single things that come back.
struct UpNext: Equatable, Sendable {
    /// An automation that starts an agent. One that only runs a script wants nobody.
    struct Automation: Equatable, Identifiable, Sendable {
        static let symbol = "clock.arrow.trianglehead.2.counterclockwise.rotate.90"

        let id, name: String
        let date: Date
        /// Nil if it begins a thread of its own.
        var threadID: String?
        var projectName = ""
    }

    struct Run: Equatable, Identifiable, Sendable {
        let id, name: String
        let since: Date
        /// The thread's colour, where only its name is known besides. In OKLCH, from 0 to 359.
        var hue: Int?
    }

    /// Something ahead, at a time that's known.
    struct Mark: Equatable, Identifiable, Sendable {
        enum Kind: Equatable, Sendable {
            case automation(Automation)
            /// These wake one shortly after the other, the last of them at the mark's time.
            /// Most do sooner, as what they wait for happens.
            case waking([Sleeper])
            /// The person put these off alone, all until the mark's time.
            case returning([Attention.PutOff])
        }
        let date: Date
        let kind: Kind

        var id: String {
            switch kind {
            case .automation(let item): item.id
            case .waking(let sleepers): "waking-\(sleepers.first?.id ?? "")"
            case .returning(let things): "returning-\(things.first?.id ?? "")"
            }
        }
    }

    struct Sleeper: Equatable, Identifiable, Sendable {
        let id, name: String
    }

    /// The one that has worked the longest first.
    let runs: [Run]
    /// The next one first.
    let marks: [Mark]

    var isEmpty: Bool { runs.isEmpty && marks.isEmpty }

    /// - Parameters:
    ///   - runs: the one that has worked the longest first.
    ///   - automations: only those still to come.
    ///   - later: what comes back, which is there however much comes before it.
    init(
        runs: [Run], automations: [Automation], sleepers: [(date: Date, sleeper: Sleeper)],
        later: [Attention.PutOff] = [], at now: Date, limit: Int, _ calendar: Calendar = .current
    ) {
        self.runs = runs
        let single =
            automations.map { Mark(date: $0.date, kind: .automation($0)) }
            + sleepers.map { Mark(date: $0.date, kind: .waking([$0.sleeper])) }
            + Self.returning(later)
        marks = Self.gathered(single.sorted { ($0.date, $0.id) < ($1.date, $1.id) }, at: now, calendar)
            .enumerated().filter { index, mark in
                if case .returning = mark.kind { true } else { index < limit }
            }.map(\.element)
    }

    /// Those of the same minute together: one usually picks the same time for several.
    private static func returning(_ later: [Attention.PutOff]) -> [Mark] {
        Dictionary(grouping: later) { ($0.until.timeIntervalSinceReferenceDate / 60).rounded(.down) }
            .values.map { things in
                let things = things.sorted { Attention.Entry.comesBefore($0.entry, $1.entry) }
                return Mark(date: things.map(\.until).max() ?? .distantFuture, kind: .returning(things))
            }
    }

    /// Puts those that wake one after the other together, the further away the more of them.
    /// Each day has its own.
    private static func gathered(
        _ marks: [Mark], at now: Date, _ calendar: Calendar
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
