import Foundation

/// How often a schedule comes round, for those a person would set, to say and to change it.
/// The rest stays as cron has it.
enum Cadence: Equatable, Sendable {
    case minutes(Int)
    case hours(Int, minute: Int)
    case daily(Time)
    case weekdays(Time)
    /// Sunday is 0.
    case weekly(day: Int, Time)
    case other(String)

    struct Time: Equatable, Sendable {
        var hour, minute: Int
    }

    init(cron: String) {
        let parts = cron.split(separator: " ").map(String.init)
        self = Self.known(parts) ?? .other(parts.joined(separator: " "))
    }

    private static func known(_ parts: [String]) -> Self? {
        guard parts.count == 5, parts[2] == "*", parts[3] == "*" else { return nil }
        let (minute, hour, day) = (parts[0], parts[1], parts[4])
        if hour == "*", day == "*", let step = step(minute, below: 60) { return .minutes(step) }
        guard let minute = number(minute, below: 60) else { return nil }
        if day == "*", let step = step(hour, below: 24) { return .hours(step, minute: minute) }
        guard let hour = number(hour, below: 24) else { return nil }
        let time = Time(hour: hour, minute: minute)
        switch day {
        case "*": return .daily(time)
        case "1-5": return .weekdays(time)
        default: return number(day, below: 8).map { .weekly(day: $0 % 7, time) }
        }
    }

    private static func number(_ text: String, below end: Int) -> Int? {
        guard text.allSatisfy(\.isNumber), let number = Int(text), number < end else { return nil }
        return number
    }

    private static func step(_ text: String, below end: Int) -> Int? {
        if text == "*" { return 1 }
        guard text.hasPrefix("*/"), let step = number(String(text.dropFirst(2)), below: end), step > 0
        else { return nil }
        return step
    }

    var cron: String {
        switch self {
        case .minutes(let step): "\(Self.every(step)) * * * *"
        case .hours(let step, let minute): "\(minute) \(Self.every(step)) * * *"
        case .daily(let time): "\(time.minute) \(time.hour) * * *"
        case .weekdays(let time): "\(time.minute) \(time.hour) * * 1-5"
        case .weekly(let day, let time): "\(time.minute) \(time.hour) * * \(day)"
        case .other(let cron): cron
        }
    }

    private static func every(_ step: Int) -> String { step == 1 ? "*" : "*/\(step)" }

    // MARK: - In words

    /// "Every 10 minutes", "Weekdays, 8:30"; nil if only cron says it.
    func words(_ locale: Locale = .autoupdatingCurrent) -> String? {
        switch self {
        case .minutes(let step): return Self.every(step, "minute")
        case .hours(let step, let minute):
            let hours = Self.every(step, "hour")
            return minute == 0 ? hours : "\(hours), :" + String(format: "%02d", minute)
        case .daily(let time): return "Daily, \(time.words(locale))"
        case .weekdays(let time): return "Weekdays, \(time.words(locale))"
        case .weekly(let day, let time): return "\(Self.day(day, locale)), \(time.words(locale))"
        case .other: return nil
        }
    }

    static func every(_ count: Int, _ unit: String) -> String {
        count == 1 ? "Every \(unit)" : "Every \(count) \(unit)s"
    }

    static func day(_ day: Int, _ locale: Locale = .autoupdatingCurrent) -> String {
        var calendar = Calendar.current
        calendar.locale = locale
        return calendar.standaloneWeekdaySymbols[day]
    }
}

extension Cadence.Time {
    static let zone = TimeZone(identifier: "UTC") ?? .current

    /// The clock's hands alone, for a day and a zone that nobody sees.
    var date: Date {
        get { Date(timeIntervalSinceReferenceDate: Double(hour * 60 + minute) * 60) }
        set {
            let minutes = Int(newValue.timeIntervalSinceReferenceDate / 60)
            (hour, minute) = ((minutes / 60 % 24 + 24) % 24, (minutes % 60 + 60) % 60)
        }
    }

    func words(_ locale: Locale) -> String {
        var style = Date.FormatStyle(date: .omitted, time: .shortened, locale: locale)
        style.timeZone = Self.zone
        return date.formatted(style)
    }
}

extension Automation.Trigger {
    /// Only what repeats; with its place, if clocks show another time there.
    func words(at now: Date = .now, here: TimeZone = .current) -> String? {
        guard case .schedule(let cron, let zone) = self else { return nil }
        let cadence = Cadence(cron: cron)
        let words = cadence.words() ?? cron
        if case .minutes = cadence { return words }
        guard let place = Self.place(zone, at: now, here: here) else { return words }
        return "\(words) (\(place))"
    }

    static func place(_ zone: String, at now: Date = .now, here: TimeZone = .current) -> String? {
        guard let there = TimeZone(identifier: zone),
            there.secondsFromGMT(for: now) != here.secondsFromGMT(for: now)
        else { return nil }
        return zone.split(separator: "/").last?.replacingOccurrences(of: "_", with: " ")
    }
}

/// A cadence on its way to be another, with something to begin with for each kind.
struct CadenceDraft: Equatable {
    enum Kind: CaseIterable, Identifiable {
        case minutes, hours, daily, weekdays, weekly, other
        var id: Self { self }

        var title: String {
            switch self {
            case .minutes: "Minutes"
            case .hours: "Hours"
            case .daily: "Daily"
            case .weekdays: "Weekdays"
            case .weekly: "Weekly"
            case .other: "Cron"
            }
        }
    }

    var kind: Kind
    var minutes = 10
    var hours = 1
    var minute = 0
    var time = Cadence.Time(hour: 9, minute: 0)
    var day = 1
    var cron: String

    init(cron: String) {
        let cadence = Cadence(cron: cron)
        self.cron = cadence.cron
        switch cadence {
        case .minutes(let step): (kind, minutes) = (.minutes, step)
        case .hours(let step, let minute): (kind, hours, self.minute) = (.hours, step, minute)
        case .daily(let time): (kind, self.time) = (.daily, time)
        case .weekdays(let time): (kind, self.time) = (.weekdays, time)
        case .weekly(let day, let time): (kind, self.day, self.time) = (.weekly, day, time)
        case .other: kind = .other
        }
    }

    var cadence: Cadence {
        switch kind {
        case .minutes: .minutes(minutes)
        case .hours: .hours(hours, minute: minute)
        case .daily: .daily(time)
        case .weekdays: .weekdays(time)
        case .weekly: .weekly(day: day, time)
        case .other: .other(cron.trimmingCharacters(in: .whitespaces))
        }
    }

    /// The usual steps, and the one it has.
    static func steps(_ usual: [Int], with own: Int) -> [Int] { Set(usual + [own]).sorted() }
}
