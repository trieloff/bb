import Foundation
import Testing

@testable import BBVision

struct SendTimesTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        calendar.locale = Locale(identifier: "en_GB")
        return calendar
    }

    private func date(_ day: Int, _ hour: Int, _ minute: Int = 0) throws -> Date {
        try #require(
            calendar.date(
                from: DateComponents(year: 2031, month: 6, day: day, hour: hour, minute: minute)))
    }

    @Test func offersWhatIsStillToCome() throws {
        // June 5th, 2031 is a Thursday.
        let thursday = SendTime.all(from: try date(5, 14, 32), in: calendar)
        #expect(
            thursday.map(\.title) == [
                "In 5 minutes", "In 30 minutes", "In 1 hour", "In 2 hours", "This evening",
                "Tomorrow morning", "On Monday",
            ])
        #expect(
            try thursday.suffix(3).map(\.date) == [date(5, 18), date(6, 9), date(9, 9)])

        // The evening has begun, and on a Sunday Monday is tomorrow.
        let sunday = SendTime.all(from: try date(8, 19), in: calendar).map(\.title)
        #expect(sunday.suffix(2) == ["In 2 hours", "Tomorrow morning"])
        // On a Monday it's the next one.
        #expect(try SendTime.all(from: date(9, 7), in: calendar).last?.date == date(16, 9))
    }

    @Test func saysTheDayWhereItIsnTToday() throws {
        let now = try date(5, 14)
        let words = { SendTime.words(for: $0, from: now, in: calendar) }
        #expect(try words(date(5, 18)).hasPrefix("at "))
        #expect(try words(date(6, 9)).hasPrefix("tomorrow at "))
        #expect(try words(date(9, 9)).hasPrefix("on Monday at "))
        #expect(try words(date(20, 9)).contains("20"))
    }
}
