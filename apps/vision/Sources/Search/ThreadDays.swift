import Foundation

/// Families of threads by the day they last had news or, for snoozed ones, the
/// day they're back.
struct ThreadDays: Equatable, Sendable {
    struct Day: Identifiable, Equatable, Sendable {
        let start: Date
        let title: String
        var families: [ThreadFamily]

        var id: Date { start }

        /// Those folded into their parent's row, too.
        var count: Int { Self.count(families) }

        private static func count(_ families: [ThreadFamily]) -> Int {
            families.reduce(0) { $0 + 1 + count($1.members) }
        }
    }

    private(set) var days: [Day] = []
    private let horizon: Date?
    /// Threads settled within this were settled together.
    private static let moment: TimeInterval = 60

    var families: [ThreadFamily] { days.flatMap(\.families) }

    /// How many threads a day has; nil while the pages still to come may have more of it.
    func count(of day: Day, isGrowing: Bool) -> Int? {
        guard isGrowing else { return day.count }
        // A little more, for one that was settled together with its parent around midnight.
        guard let horizon, day.start - Self.moment > horizon else { return nil }
        return day.count
    }

    /// `archived` begins with the latest and may go on: whatever is older than
    /// `horizon` waits, or it would end up between the rows there already.
    init(
        open: [ThreadSummary], archived: [ThreadSummary], horizon: Date?, decisions: Decisions?,
        scope: AppPlaces.Scope, sieve: ThreadSieve, at time: Date, calendar: Calendar = .current
    ) {
        self.horizon = horizon
        let current = Set(open.map(\.id))
        var seen = current
        let settled = archived.filter { seen.insert($0.id).inserted }
        let places = Dictionary(settled.map { ($0.id, $0.archivedAt ?? .distantPast) }) { a, _ in a }
        let threads = (open + settled.map { Self.apartUnlessTogether($0, places) })
            .filter(sieve.leaves)
        func shelf(_ thread: ThreadSummary) -> ThreadShelf {
            if thread.archivedAt != nil { return .settled }
            return decisions.map { ThreadShelves.shelf(of: thread, $0, at: time) } ?? .now
        }
        let families = ThreadFamily.families(
            of: threads, coordinators: Set(decisions?.coordinators.keys.map(\.self) ?? []),
            on: shelf, since: { $0.archivedAt ?? $0.attentionAt })
        let isByWaking = scope == .snoozed
        var dated: [(date: Date, family: ThreadFamily)] = []
        for family in families where scope.has(family.shelf) {
            let date =
                isByWaking
                ? decisions?.snoozes[family.id]?.until ?? time : Self.date(of: family, at: time)
            if !isByWaking, let horizon, date < horizon { continue }
            dated.append((date, family))
        }
        dated.sort { a, b in
            if a.date != b.date { return isByWaking ? a.date < b.date : a.date > b.date }
            return (b.family.thread.attentionAt, a.family.id)
                < (a.family.thread.attentionAt, b.family.id)
        }
        for (date, family) in dated {
            let start = calendar.startOfDay(for: date)
            if days.last?.start == start {
                days[days.count - 1].families.append(family)
            } else {
                days.append(
                    Day(
                        start: start, title: Self.title(of: start, from: time, calendar),
                        families: [family]))
            }
        }
    }

    /// One that works has news all the time.
    private static func date(of family: ThreadFamily, at time: Date) -> Date {
        if let archivedAt = family.thread.archivedAt { return archivedAt }
        return family.state == .running ? time : min(family.thread.attentionAt, time)
    }

    /// A thread that wasn't settled together with its parent stands by itself, on its own
    /// day. Either may come with a later page, and would change a row that's there already.
    private static func apartUnlessTogether(
        _ thread: ThreadSummary, _ places: [String: Date]
    ) -> ThreadSummary {
        guard let parent = thread.familyID, let date = thread.archivedAt,
            places[parent].map({ abs($0.timeIntervalSince(date)) > moment }) ?? true
        else { return thread }
        var thread = thread
        thread.parentID = nil
        return thread
    }

    static func title(of day: Date, from time: Date, _ calendar: Calendar = .current) -> String {
        let distance = calendar.dateComponents(
            [.day], from: calendar.startOfDay(for: time), to: day
        ).day ?? 0
        let isThisYear = calendar.isDate(day, equalTo: time, toGranularity: .year)
        return switch distance {
        case 0: "Today"
        case 1: "Tomorrow"
        case -1: "Yesterday"
        case -6 ... -2, 2...6: day.formatted(.dateTime.weekday(.wide))
        default:
            isThisYear
                ? day.formatted(.dateTime.day().month(.wide))
                : day.formatted(.dateTime.day().month(.wide).year())
        }
    }
}
