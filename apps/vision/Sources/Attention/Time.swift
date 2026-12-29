import SwiftUI

/// Time is told in two ways only: how long for what goes on now, and when for what's over or
/// still to come.
extension Date {
    /// How long it has gone on, in its largest unit: "48 min", "3 h" or "2 days".
    func howLong(until now: Date, for locale: Locale = .autoupdatingCurrent) -> String {
        let minutes = max(1, Int(now.timeIntervalSince(self) / 60))
        if minutes < 60 { return "\(minutes) min" }
        if minutes < 24 * 60 { return "\(minutes / 60) h" }
        return Duration.seconds(minutes / (24 * 60) * 86_400)
            .formatted(.units(allowed: [.days], width: .wide).locale(locale))
    }

    enum Place {
        /// "Yesterday", "Sun", "3 Mar"
        case row
        /// The same after other words: "yesterday"
        case sentence
        /// A day as a title: "Today", "Yesterday", "Sunday", "3 March"
        case heading
    }

    /// When it was or will be: "17:03" today, else the day. Ahead the time goes along, as it's
    /// what one waits for: "Tomorrow 09:00".
    /// - Parameter hasClock: whether it does. A guess is too rough for that.
    func when(
        from now: Date, in place: Place = .row, hasClock: Bool = true,
        calendar: Calendar = .current, for locale: Locale = .autoupdatingCurrent
    ) -> String {
        let days = calendar.dateComponents(
            [.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: self)
        ).day ?? 0
        func style(
            _ date: Date.FormatStyle.DateStyle = .omitted, _ time: Date.FormatStyle.TimeStyle = .omitted
        ) -> Date.FormatStyle {
            .init(date: date, time: time, locale: locale, calendar: calendar, timeZone: calendar.timeZone)
        }
        func named(_ day: Int) -> String {
            let names = RelativeDateTimeFormatter()
            names.locale = locale
            names.dateTimeStyle = .named
            names.formattingContext = place == .sentence ? .middleOfSentence : .beginningOfSentence
            return names.localizedString(from: DateComponents(day: day))
        }
        let clock = formatted(style(.omitted, .shortened))
        let isHeading = place == .heading
        let day: String
        switch days {
        case 0:
            if !isHeading { return clock }
            day = named(0)
        case -1, 1: day = named(days)
        case -6 ... -2, 2...6: day = formatted(style().weekday(isHeading ? .wide : .abbreviated))
        default:
            let date = style().day().month(isHeading ? .wide : .abbreviated)
            day = formatted(calendar.isDate(self, equalTo: now, toGranularity: .year) ? date : date.year())
        }
        return days > 0 && hasClock && !isHeading ? "\(day) \(clock)" : day
    }
}

extension Text {
    /// How long something has gone on, which the system keeps right by itself: for widgets and
    /// the Live Activity, which are drawn seldom. It has the system's words, "3 hr" for "3 h".
    static func howLong(since date: Date) -> Text {
        Text(
            .currentDate,
            format: .offset(
                to: date, allowedFields: [.day, .hour, .minute], maxFieldCount: 1, sign: .never))
    }
}

/// The same with a place of its own.
///
/// Such a text wants all the room there is. Were it to say how much it needs, by
/// `fixedSize`, iOS would draw nothing of a whole Live Activity.
struct HowLong: View {
    let since: Date
    var alignment = Alignment.leading
    @ScaledMetric(relativeTo: .callout) private var width = 56.0

    var body: some View {
        Text.howLong(since: since)
            // "min" where "minutes" doesn't fit.
            .textVariant(.sizeDependent)
            .monospacedDigit()
            .lineLimit(1)
            .multilineTextAlignment(alignment == .leading ? .leading : .trailing)
            .frame(width: width, alignment: alignment)
    }
}

extension Attention.Entry {
    /// For how long it waits. A failure is over, so it has when that was.
    func time(at now: Date) -> String {
        isOver ? since.when(from: now) : since.howLong(until: now)
    }

    fileprivate var isOver: Bool { kind == .failed }

    /// `standing` for what's drawn seldom.
    func lastingStanding(at now: Date) -> Text {
        let time = isOver ? Text(since.when(from: now)) : Text.howLong(since: since)
        if waiting > 0 { return Text("\(Word.waiting(waiting)), \(time)") }
        return isWorkers ? Text("\(title), \(time)") : time
    }

    /// `spokenStanding` for the same: nothing counts on while it's read.
    func lastingSpokenStanding(at now: Date) -> String {
        let time = since.when(from: now, in: .sentence)
        if waiting > 0 { return "\(Word.waiting(waiting)) since \(time)" }
        return isWorkers ? "\(title), since \(time)" : "Since \(time)"
    }
}
