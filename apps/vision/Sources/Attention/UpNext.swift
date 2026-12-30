import Foundation

/// What goes on and what comes, on one line of time: the threads at work, the automations
/// that start an agent, and the snoozes that end.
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
    let runs: [Run]
    /// The next one first.
    let marks: [Mark]

    var isEmpty: Bool { runs.isEmpty && marks.isEmpty }

    /// - Parameters:
    ///   - runs: the one that has worked the longest first.
    ///   - automations: only those still to come.
    init(
        runs: [Run], automations: [Automation], sleepers: [(date: Date, sleeper: Sleeper)],
        at now: Date, limit: Int, _ calendar: Calendar = .current
    ) {
        self.runs = runs
        let single =
            automations.map { Mark(date: $0.date, kind: .automation($0)) }
            + sleepers.map { Mark(date: $0.date, kind: .waking([$0.sleeper])) }
        marks = Array(
            Self.gathered(single.sorted { ($0.date, $0.id) < ($1.date, $1.id) }, at: now, calendar)
                .prefix(limit))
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

extension Date {
    /// As short as a time ahead gets: "17:30", "Tue 09:00", "Sun" or "5 Jan".
    func guess(from now: Date, _ calendar: Calendar = .current, for locale: Locale = .autoupdatingCurrent) -> String {
        let time = Date.FormatStyle(date: .omitted, time: .shortened, locale: locale)
        if calendar.isDate(self, inSameDayAs: now) {
            return formatted(time)
        }
        // The same weekday comes again.
        if timeIntervalSince(now) > 6 * 86400 {
            return formatted(.dateTime.day().month(.abbreviated).locale(locale))
        }
        let day = formatted(.dateTime.weekday(.abbreviated).locale(locale))
        return timeIntervalSince(now) < 86400
            ? "\(day) \(formatted(time))" : day
    }
}
