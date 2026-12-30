import Foundation

/// Who's at work and what comes, as the plugin says it for a widget.
struct OneCardNext: Equatable, Sendable, Decodable {
    struct Run: Equatable, Sendable, Decodable {
        let threadId, title: String
        let since: Date
        let hue: Int?
    }

    struct Automation: Equatable, Sendable, Decodable {
        let id, name: String
        let at: Date
        let threadId: String?
    }

    struct Snooze: Equatable, Sendable, Decodable {
        let threadId, title: String
        let until: Date
    }

    /// How many threads at work the plugin names; the others are only counted.
    static let most = 8

    var running: [Run] = []
    /// Nil if the server couldn't read them.
    var automations: [Automation]?
    var snoozes: [Snooze] = []
    /// How many threads are at work, and how many have news.
    var active = 0
    var unread = 0

    init(
        running: [Run] = [], automations: [Automation]? = nil, snoozes: [Snooze] = [], active: Int = 0,
        unread: Int = 0
    ) {
        self.running = running
        self.automations = automations
        self.snoozes = snoozes
        self.active = active
        self.unread = unread
    }

    private enum Key: CodingKey { case running, automations, snoozes, active, unread }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: Key.self)
        running = try values.decode(KnownElements<Run>.self, forKey: .running).elements
        automations = try values.decodeIfPresent(KnownElements<Automation>.self, forKey: .automations)?.elements
        snoozes = try values.decode(KnownElements<Snooze>.self, forKey: .snoozes).elements
        active = try values.decode(Int.self, forKey: .active)
        unread = try values.decode(Int.self, forKey: .unread)
    }

    /// As the app has it, at a time after the answer.
    func upNext(at now: Date, _ calendar: Calendar = .current) -> UpNext {
        UpNext(
            runs: running.map { .init(id: $0.threadId, name: $0.title, since: $0.since, hue: $0.hue) },
            automations: (automations ?? []).filter { $0.at > now }.map {
                .init(id: $0.id, name: $0.name, date: $0.at, threadID: $0.threadId)
            },
            sleepers: snoozes.filter { $0.until > now }.map {
                (date: $0.until, sleeper: .init(id: $0.threadId, name: $0.title))
            }, at: now, limit: 12, calendar)
    }
}

extension OneCardNext.Run {
    private enum Key: CodingKey { case threadId, title, since, hue }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: Key.self)
        self.init(
            threadId: try values.decode(String.self, forKey: .threadId),
            title: try values.decode(String.self, forKey: .title),
            since: try values.time(.since), hue: try values.decodeIfPresent(Int.self, forKey: .hue))
    }
}

extension OneCardNext.Automation {
    private enum Key: CodingKey { case id, name, at, threadId }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: Key.self)
        self.init(
            id: try values.decode(String.self, forKey: .id), name: try values.decode(String.self, forKey: .name),
            at: try values.time(.at), threadId: try values.decodeIfPresent(String.self, forKey: .threadId))
    }
}

extension OneCardNext.Snooze {
    private enum Key: CodingKey { case threadId, title, until }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: Key.self)
        self.init(
            threadId: try values.decode(String.self, forKey: .threadId),
            title: try values.decode(String.self, forKey: .title), until: try values.time(.until))
    }
}

extension KeyedDecodingContainer {
    /// In ISO 8601, as the plugin writes a time here.
    fileprivate func time(_ key: Key) throws -> Date {
        try Date(try decode(String.self, forKey: key), strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true))
    }
}

/// Which hours the widget's line of time has, and where on it a time lies.
///
/// It has five columns of one hour. If nothing comes by then, they stand for two hours or
/// three, up to the first thing that does. If that's further off, as tomorrow or on Sunday, it
/// has the last column to itself, with its day, and the line has a gap before it.
struct OneCardAxis: Equatable {
    static let columns = 5
    /// What lies further to the right has no room for a name.
    private static let last = 4.2
    /// How much of a column there is before now, at least.
    private static let past = 0.75

    let start: Date
    /// How long a column is.
    let step: TimeInterval
    let marks: [UpNext.Mark]
    /// Whether the only mark is beyond the hours, in the last column.
    let hasGap: Bool

    init(_ marks: [UpNext.Mark], at now: Date, _ calendar: Calendar = .current) {
        func start(of hours: Int) -> Date {
            let time = now - Self.past * 3600 * Double(hours)
            let hour = calendar.dateInterval(of: .hour, for: time)?.start ?? time
            return hour - Double(calendar.component(.hour, from: time) % hours) * 3600
        }
        func reaches(_ hours: Int, _ date: Date) -> Bool {
            date.timeIntervalSince(start(of: hours)) <= Self.last * 3600 * Double(hours)
        }
        let hours = marks.first.map { first in [1, 2, 3].first { reaches($0, first.date) } } ?? 1
        self.start = start(of: hours ?? 1)
        step = 3600 * Double(hours ?? 1)
        hasGap = hours == nil
        self.marks = hours.map { hours in marks.filter { reaches(hours, $0.date) } } ?? Array(marks.prefix(1))
    }

    /// From 0 at the left edge to 1 at the right one, or to the gap.
    func place(_ date: Date) -> Double {
        min(end, max(0, date.timeIntervalSince(start) / step / Double(Self.columns)))
    }

    /// Where the hours end.
    var end: Double { hasGap ? 0.76 : 1 }

    func place(of mark: UpNext.Mark) -> Double { hasGap ? line(Self.columns - 1) : place(mark.date) }

    /// Where a column begins.
    func line(_ column: Int) -> Double { Double(column) / Double(Self.columns) }

    /// The time at which it does.
    func time(_ column: Int) -> Date { start + step * Double(column) }
}

/// The marks of a line that are too close for a name each are one, with all their names.
struct OneCardMark: Equatable, Identifiable {
    private(set) var marks: [UpNext.Mark]
    let place: Double

    /// A sign with a few letters beside it.
    private static let width = 0.19

    static func gathered(_ axis: OneCardAxis) -> [Self] {
        axis.marks.reduce(into: []) { all, mark in
            let place = axis.place(of: mark)
            if let last = all.last, place - last.place < width {
                all[all.count - 1].marks.append(mark)
            } else {
                all.append(.init(marks: [mark], place: place))
            }
        }
    }

    var id: String { marks[0].id }
    var name: String { marks.flatMap(\.names).joined(separator: ", ") }
    var symbol: String { marks[0].symbol }
    /// The first of them that's about a thread.
    var threadID: String? { marks.lazy.compactMap(\.threadID).first }
}

extension UpNext.Mark {
    var names: [String] {
        switch kind {
        case .automation(let item): [item.name]
        case .waking(let sleepers): sleepers.map(\.name)
        case .returning(let things): things.map(\.entry.text)
        }
    }

    var symbol: String {
        switch kind {
        case .automation: UpNext.Automation.symbol
        case .waking, .returning: "moon.zzz"
        }
    }

    var threadID: String? {
        switch kind {
        case .automation(let item): item.threadID
        case .waking(let sleepers): sleepers.first?.id
        case .returning(let things): things.first?.entry.threadID
        }
    }

    /// The last of those that wake does so by then, most of them sooner.
    func spoken(from now: Date) -> String {
        let time = date.when(from: now, in: .sentence)
        switch kind {
        case .automation, .returning: return "\(names.formatted()), \(time)"
        case .waking(let sleepers): return "\(names.formatted()) \(sleepers.count == 1 ? "wakes" : "wake") by \(time)"
        }
    }
}
