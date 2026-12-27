import Foundation

/// All that was open in the last week: every issue, pull request and thread as one
/// line from when it was opened to when it was finished. Laid on each other, the oldest
/// at the bottom, they're as high as there was work.
struct Water: Equatable, Sendable {
    struct Line: Equatable, Sendable {
        /// In minutes since `start`.
        var opened: Double
        /// Infinite while it's open.
        var closed: Double
        /// Whether it's a pull request that was merged.
        var landed = false
        /// Each belongs to one part of the work only.
        var group = 0

        func isOpen(at time: Double) -> Bool { opened <= time && closed > time }
    }

    let start: Date
    /// The oldest first.
    let lines: [Line]
    /// The parts of the work each coordinator looks after, by its thread.
    let groups: [String: Set<Int>]
    /// The most one coordinator had open at once.
    let largest: Int

    init(start: Date, lines: [Line], groups: [String: Set<Int>] = [:]) {
        self.start = start
        self.lines = lines.sorted { ($0.opened, $0.closed) < ($1.opened, $1.closed) }
        let used = Dictionary(grouping: lines, by: \.group)
        self.groups = groups.mapValues { $0.filter { used[$0] != nil } }
        largest = groups.values.map { Self.peak(of: $0.flatMap { used[$0] ?? [] }) }.max() ?? 0
    }

    /// The most that was open at once.
    private static func peak(of lines: [Line]) -> Int {
        let steps = lines.flatMap { [($0.opened, 1), ($0.closed, -1)] }.sorted { $0 < $1 }
        var open = 0
        return steps.reduce(0) { most, step in
            open += step.1
            return max(most, open)
        }
    }

    /// Whether a coordinator has any of it.
    func isThere(for coordinator: String) -> Bool { groups[coordinator]?.isEmpty == false }

    /// In minutes since `start`.
    func minutes(at date: Date) -> Double { date.timeIntervalSince(start) / 60 }

    func open(at date: Date) -> Int {
        let time = minutes(at: date)
        return lines.count { $0.isOpen(at: time) }
    }

    /// What a coordinator looks after.
    func of(_ coordinator: String) -> [Line] {
        guard let groups = groups[coordinator] else { return [] }
        return lines.filter { groups.contains($0.group) }
    }

    /// Whose each line is, by its place among these coordinators. Those of nobody come after
    /// the last.
    func owners(among coordinators: [String]) -> [Int] {
        var owners: [Int: Int] = [:]
        for (place, id) in coordinators.enumerated() {
            for group in groups[id] ?? [] where owners[group] == nil { owners[group] = place }
        }
        return lines.map { owners[$0.group] ?? coordinators.count }
    }
}

// MARK: - The plugin's answer

extension Water {
    /// What the plugin has of the last week. Kept on the device as it came.
    struct Work: Codable, Equatable, Sendable {
        /// Pairs of numbers: how many minutes after the one before it was opened, and after
        /// how many it was finished, or -1.
        struct Group: Codable, Equatable, Sendable {
            var issues: [Double]
            var pulls: [Double]
            var dropped: [Double]
            var threads: [Double]
        }
        struct Coordinator: Codable, Equatable, Sendable {
            let threadId: String
            let groups: [Int]
        }

        let start: Double
        let groups: [Group]
        let coordinators: [Coordinator]
    }

    init(_ work: Work) {
        var lines: [Line] = []
        for (index, group) in work.groups.enumerated() {
            for (pairs, isPull) in [
                (group.issues, false), (group.pulls, true), (group.dropped, false), (group.threads, false),
            ] {
                var opened = 0.0
                for place in stride(from: 0, to: pairs.count - 1, by: 2) {
                    opened += pairs[place]
                    let time = pairs[place + 1]
                    lines.append(
                        Line(
                            opened: opened, closed: time < 0 ? .infinity : opened + time,
                            landed: isPull && time >= 0, group: index))
                }
            }
        }
        self.init(
            start: Date(timeIntervalSince1970: work.start / 1000), lines: lines,
            groups: Dictionary(work.coordinators.map { ($0.threadId, Set($0.groups)) }) {
                $0.union($1)
            })
    }
}

// MARK: - In words

extension [Water.Line] {
    /// "16 open, most for less than two days"; nil when nothing is.
    func spoken(at time: Double) -> String? {
        let ages = filter { $0.isOpen(at: time) }.map { time - $0.opened }.sorted()
        guard !ages.isEmpty else { return nil }
        let middle = ages[ages.count / 2]
        let day = 24.0 * 60
        let spans = [
            (60, "an hour"), (day, "a day"), (2 * day, "two days"), (7 * day, "a week"),
            (14 * day, "two weeks"), (30 * day, "a month"), (84 * day, "twelve weeks"),
        ]
        let span = spans.first { middle < $0.0 }.map { "less than \($0.1)" } ?? "more than twelve weeks"
        return ages.count == 1 ? "1 open, for \(span)" : "\(ages.count) open, most for \(span)"
    }
}

extension Water {
    /// How it stands against a week ago: "72 fewer than a week ago".
    func change(at date: Date) -> String {
        let more = open(at: date) - open(at: date.addingTimeInterval(-7 * 24 * 3600))
        return more == 0
            ? "as many as a week ago" : "\(abs(more)) \(more < 0 ? "fewer" : "more") than a week ago"
    }
}

// MARK: - Time

/// Where a time lies. The closer to now, the more room it has: the last day takes a third
/// of the week, and so do the two days before it.
struct WaterTime: Equatable, Sendable {
    /// In minutes, as the lines have it.
    let now: Double
    /// Where now is.
    let end: Double

    static let days = 7.0
    private static let day = 24.0 * 60

    /// When the week begins.
    var from: Double { now - Self.days * Self.day }

    func x(_ time: Double) -> Double {
        guard time.isFinite else { return .infinity }
        // What's still to come goes on as evenly as time does now.
        let age = (now - time) / Self.day
        let share = age < 0 ? age / log(2) : log2(1 + age)
        return end * (1 - share / 3)
    }

    func time(at x: Double) -> Double {
        now - (exp2((1 - x / end) * 3) - 1) * Self.day
    }

    /// The most that was open at once in the week.
    func peak(of lines: [Water.Line]) -> Int {
        var steps: [(time: Double, change: Int)] = []
        for line in lines where line.closed > from && line.opened <= now {
            steps.append((max(line.opened, from), 1))
            if line.closed <= now { steps.append((line.closed, -1)) }
        }
        steps.sort { ($0.time, $0.change) < ($1.time, $1.change) }
        var open = 0
        var most = 0
        for step in steps {
            open += step.change
            most = max(most, open)
        }
        return most
    }
}
