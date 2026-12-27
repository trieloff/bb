import Observation
import SwiftUI

/// The pictures of the water a list shows. They're made away from the main thread, once
/// for each change of what's in them; scrolling only moves them.
@MainActor
@Observable
final class WaterPictures {
    /// What they depend on.
    struct Subject: Equatable, Sendable {
        /// Which water it is.
        var count = 0
        /// In steps, for time goes on while nothing changes.
        var date = Date.distantPast
        /// Of the whole list, from edge to edge.
        var width = 0.0
        var scale = 3.0
        var tint = WaterTint.light
        var band = 72.0
        var bars = 18.0
        var row = 25.0
        var names = 16.0
    }

    /// All coordinators' water.
    struct Band: Sendable {
        let date: Date
        let time: WaterTime
        let water: CGImage?
        let landed: CGImage?
        let open: Int
        let days: [WaterDay]
    }

    /// The same once more in the order of the list, to fill up as one goes through it.
    struct Strip: Sendable {
        let full: CGImage?
        let empty: CGImage?
        /// How high it is with each row more, at every few points from 0 to 1.
        let levels: [[Double]]
        /// And how many are open then.
        let open: [Int]
    }

    struct Row: Sendable {
        let image: CGImage?
        let height: Double
        let spoken: String?
    }

    private(set) var band: Band?
    private(set) var strip: Strip?
    private(set) var rows: [String: Row] = [:]

    /// The last bit to the right, where what's open goes on past now.
    nonisolated static let tail = 20.0
    /// What a row keeps clear of at the list's sides.
    nonisolated static let margin = 16.0

    @ObservationIgnored private var subject: Subject?
    @ObservationIgnored private var order: [String]?

    func clear() {
        guard subject != nil else { return }
        (subject, order) = (nil, nil)
        (band, strip) = (nil, nil)
        rows = [:]
    }

    /// - Parameter order: the coordinators as they're listed.
    func make(of water: Water, _ subject: Subject, order: [String]) async {
        guard subject.width > 60 else { return }
        if subject != self.subject {
            let made = await Self.pictures(of: water, subject)
            guard !Task.isCancelled else { return }
            self.subject = subject
            (band, rows) = made
            self.order = nil
        }
        guard order != self.order else { return }
        let strip = await Self.strip(of: water, subject, order: order)
        guard !Task.isCancelled else { return }
        self.order = order
        self.strip = strip
    }

    @concurrent
    nonisolated private static func pictures(
        of water: Water, _ subject: Subject
    ) async -> (Band, [String: Row]) {
        let time = WaterTime(now: water.minutes(at: subject.date), end: subject.width - tail)
        let painter = painter(of: water, subject, time)
        var bars = painter
        bars.size.height = subject.bars
        let band = Band(
            date: subject.date, time: time, water: painter.picture(of: water.lines),
            landed: bars.landed(of: water.lines), open: water.open(at: subject.date),
            days: WaterDay.days(in: time, from: water.start, room: subject.names * 1.6))
        let own = water.groups.keys.map { ($0, water.of($0)) }
        let most = own.map { time.peak(of: $0.1) }.max() ?? 0
        var row = painter
        row.size = CGSize(width: subject.width - 2 * margin, height: subject.row)
        row.inset = margin
        row.height = .root(most: Double(most))
        row.soft = 4
        row.fades = false
        var rows: [String: Row] = [:]
        for (id, lines) in own {
            guard !Task.isCancelled else { break }
            // As high as it gets, to keep no more than there is.
            let share = row.height.share(of: Double(time.peak(of: lines)))
            var painter = row
            painter.size.height = (share * subject.row * subject.scale).rounded(.up) / subject.scale
            painter.height = .root(most: Double(most) * pow(painter.size.height / subject.row, 2))
            rows[id] = Row(
                image: share > 0 ? painter.picture(of: lines) : nil, height: painter.size.height,
                spoken: lines.spoken(at: time.now))
        }
        return (band, rows)
    }

    nonisolated private static func painter(
        of water: Water, _ subject: Subject, _ time: WaterTime
    ) -> WaterPainter {
        WaterPainter(
            size: CGSize(width: subject.width, height: subject.band), scale: subject.scale, time: time,
            height: .even(most: Double(time.peak(of: water.lines) + 1)), tint: subject.tint)
    }

    @concurrent
    nonisolated private static func strip(
        of water: Water, _ subject: Subject, order: [String]
    ) async -> Strip {
        let time = WaterTime(now: water.minutes(at: subject.date), end: subject.width - tail)
        let painter = painter(of: water, subject, time)
        let owners = water.owners(among: order)
        let placed = zip(water.lines, owners).enumerated().sorted {
            ($0.element.1, $0.offset) < ($1.element.1, $1.offset)
        }
        let lines = placed.map(\.element.0)
        var open = [Int](repeating: 0, count: order.count + 2)
        for (line, owner) in zip(water.lines, owners) where line.isOpen(at: time.now) {
            open[owner + 1] += 1
        }
        for place in open.indices.dropFirst() { open[place] += open[place - 1] }
        return Strip(
            full: painter.picture(of: lines), empty: painter.picture(of: lines, isGrey: true),
            levels: painter.levels(of: water.lines, owners: owners, among: order.count), open: open)
    }
}

/// A day's name below the water.
struct WaterDay: Identifiable, Equatable, Sendable {
    let id: Int
    let name: String
    let x: Double

    /// Those that have room for it.
    static func days(
        in time: WaterTime, from start: Date, room: Double = 25, calendar: Calendar = .current
    ) -> [WaterDay] {
        func minutes(_ date: Date) -> Double { date.timeIntervalSince(start) / 60 }
        let now = start.addingTimeInterval(time.now * 60)
        return (0...Int(WaterTime.days)).reversed().compactMap { ago in
            guard let day = calendar.date(byAdding: .day, value: -ago, to: calendar.startOfDay(for: now)),
                let next = calendar.date(byAdding: .day, value: 1, to: day)
            else { return nil }
            let from = max(0, time.x(max(time.from, minutes(day))))
            let to = min(time.end, time.x(min(time.now, minutes(next))))
            guard to - from > room else { return nil }
            return WaterDay(
                id: ago, name: day.formatted(.dateTime.weekday(.abbreviated)), x: (from + to) / 2)
        }
    }
}
