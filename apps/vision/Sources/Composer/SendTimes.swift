import Foundation

/// A time to send a message at, by how people put it.
struct SendTime: Equatable, Identifiable {
    enum Kind: Hashable {
        case minutes(Int)
        case evening, tomorrow, monday
    }

    let kind: Kind
    let date: Date
    var id: Kind { kind }

    var title: String {
        switch kind {
        case .minutes(5): "In 5 minutes"
        case .minutes(60): "In 1 hour"
        case .minutes(let count) where count % 60 == 0: "In \(count / 60) hours"
        case .minutes(let count): "In \(count) minutes"
        case .evening: "This evening"
        case .tomorrow: "Tomorrow morning"
        case .monday: "On Monday"
        }
    }

    /// The furthest ahead bb sends anything.
    static let latest = 365

    /// What bb offers, with the start of the next week. Evenings and mornings are
    /// when they are there.
    static func all(from now: Date, in calendar: Calendar = .current) -> [SendTime] {
        var times = [5, 30, 60, 120].map {
            SendTime(kind: .minutes($0), date: now.addingTimeInterval(Double($0) * 60))
        }
        let at = { (hour: Int, day: Date) in
            calendar.date(bySettingHour: hour, minute: 0, second: 0, of: day)
        }
        if let evening = at(18, now), evening > now {
            times.append(.init(kind: .evening, date: evening))
        }
        guard let tomorrow = calendar.date(byAdding: .day, value: 1, to: now) else { return times }
        if let morning = at(9, tomorrow) { times.append(.init(kind: .tomorrow, date: morning)) }
        if calendar.component(.weekday, from: tomorrow) != 2,
            let monday = calendar.nextDate(
                after: calendar.startOfDay(for: tomorrow), matching: DateComponents(hour: 9, minute: 0, weekday: 2),
                matchingPolicy: .nextTime)
        {
            times.append(.init(kind: .monday, date: monday))
        }
        return times
    }

    /// When that is, as the button that sends says it.
    static func words(for date: Date, from now: Date, in calendar: Calendar = .current) -> String {
        let time = date.formatted(date: .omitted, time: .shortened)
        if calendar.isDate(date, inSameDayAs: now) { return "at \(time)" }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now),
            calendar.isDate(date, inSameDayAs: tomorrow)
        {
            return "tomorrow at \(time)"
        }
        let days = date.timeIntervalSince(now) / 86400
        let day =
            days < 6
            ? date.formatted(.dateTime.weekday(.wide))
            : date.formatted(.dateTime.day().month(.abbreviated))
        return "on \(day) at \(time)"
    }
}
