import CoreGraphics
import Foundation
import SwiftUI
import Testing

@testable import BBVision

private let day = 24.0 * 60

/// Many lines of many lengths, always the same.
private func many(_ count: Int, until now: Double) -> [Water.Line] {
    (0..<count).map { index in
        let share = Double(index * 7919 % count) / Double(count)
        let opened = now - share * 9 * day
        let time = pow(10, Double(index * 31 % 40) / 10)
        return Water.Line(
            opened: opened, closed: opened + time > now ? .infinity : opened + time,
            landed: index % 3 == 0, group: index % 45)
    }
}

struct WaterTests {
    private let answer = """
        {"start":1700000000000,"since":1700000000000,
         "groups":[
           {"issues":[0,-1,60,120],"pulls":[30,30],"dropped":[],"threads":[]},
           {"issues":[],"pulls":[10,-1],"dropped":[5,10],"threads":[100,-1]}],
         "coordinators":[{"threadId":"a","groups":[0]},{"threadId":"b","groups":[]}],"later":1}
        """

    private func water() throws -> Water {
        Water(try JSONDecoder().decode(Water.Work.self, from: Data(answer.utf8)))
    }

    @Test func readsPairs() throws {
        let water = try water()
        #expect(water.lines.map(\.opened) == [0, 5, 10, 30, 60, 100])
        #expect(water.lines.map(\.closed) == [.infinity, 15, .infinity, 60, 180, .infinity])
        #expect(water.lines.map(\.landed) == [false, false, false, true, false, false])
        #expect(water.of("a").count == 3)
        #expect(water.of("b").isEmpty)
        #expect(water.of("nobody").isEmpty)
        #expect(water.owners(among: ["b", "a"]) == [1, 2, 2, 1, 1, 2])
        #expect(water.largest == 2)
        #expect(water.isThere(for: "a") && !water.isThere(for: "b") && !water.isThere(for: "nobody"))
    }

    /// So one is as high beside a name as in the list.
    @Test func measuresTheLargestAsTheWeekDoes() {
        let now = 9 * day
        let lines = many(3500, until: now)
        let water = Water(
            start: .distantPast, lines: lines,
            groups: Dictionary(uniqueKeysWithValues: (0..<45).map { ("\($0)", [$0]) }))
        let time = WaterTime(now: now, end: 100)
        #expect(water.largest == (0..<45).map { time.peak(of: water.of("\($0)")) }.max())
    }

    @Test func keepsWhatItRead() throws {
        let work = try JSONDecoder().decode(Water.Work.self, from: Data(answer.utf8))
        let again = try JSONDecoder().decode(Water.Work.self, from: try JSONEncoder().encode(work))
        #expect(again == work)
    }

    @Test func countsWhatIsOpen() throws {
        let water = try water()
        let counts = [0, 7, 12, 31, 61, 181].map {
            water.open(at: water.start.addingTimeInterval($0 * 60))
        }
        #expect(counts == [1, 2, 3, 3, 3, 3])
        #expect(water.change(at: water.start.addingTimeInterval(7200)) == "4 more than a week ago")
    }

    @Test func saysHowLongMostAreOpen() {
        func open(_ ages: [Double]) -> String? {
            ages.map { Water.Line(opened: 1000 * day - $0 * day, closed: .infinity) }
                .spoken(at: 1000 * day)
        }
        #expect(open([]) == nil)
        #expect(open([0.5]) == "1 open, for less than a day")
        #expect(open([0.1, 1.5, 1.6, 40]) == "4 open, most for less than two days")
        #expect(open([1, 200, 300]) == "3 open, most for more than twelve weeks")
    }

    // MARK: - Time

    @Test func givesTheLastDayAThird() {
        let time = WaterTime(now: 7 * day, end: 300)
        #expect(time.x(7 * day) == 300)
        #expect(abs(time.x(6 * day) - 200) < 0.001)
        #expect(abs(time.x(4 * day) - 100) < 0.001)
        #expect(abs(time.x(0)) < 0.001)
        #expect(time.x(7 * day + 60) > 300)
        #expect(time.x(.infinity) == .infinity)
        for x in stride(from: 0.0, through: 300, by: 7) {
            #expect(abs(time.x(time.time(at: x)) - x) < 0.0001)
        }
    }

    @Test func findsTheMostThatWasOpen() {
        let now = 30 * day
        let time = WaterTime(now: now, end: 300)
        let lines = many(3500, until: now)
        var most = 0
        for line in lines where line.opened >= time.from {
            most = max(most, lines.count { $0.isOpen(at: line.opened) })
        }
        #expect(time.peak(of: lines) == max(most, lines.count { $0.isOpen(at: time.from) }))
    }

    @Test func namesTheDaysThatHaveRoom() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Europe/Berlin"))
        // A Sunday, 18:00.
        let start = Date(timeIntervalSince1970: 1_798_390_800 - 30 * 24 * 3600)
        let days = WaterDay.days(
            in: WaterTime(now: 30 * day, end: 382), from: start, calendar: calendar)
        #expect(days.last?.id == 0)
        #expect(days.count > 4)
        #expect(days.map(\.x) == days.map(\.x).sorted())
        #expect(days.allSatisfy { (0...382).contains($0.x) })
    }

    // MARK: - Pictures

    /// Alpha at each point, the lowest row first.
    private func column(_ image: CGImage, at x: Int) throws -> [UInt8] {
        let data = try #require(image.dataProvider?.data as Data?)
        return (0..<image.height).reversed().map { data[($0 * image.width + x) * 4 + 3] }
    }

    @Test func isAsHighAsThereIsOpen() throws {
        let now = 30 * day
        let lines = many(3500, until: now)
        let time = WaterTime(now: now, end: 280)
        let most = Double(time.peak(of: lines))
        let painter = WaterPainter(
            size: CGSize(width: 300, height: 200), scale: 1, time: time, height: .even(most: most),
            tint: .light, soft: 0.001)
        let image = try #require(painter.picture(of: lines))
        #expect(image.width == 300)
        #expect(image.height == 200)
        for x in [3, 60, 150, 240, 279] {
            let open = lines.count { $0.isOpen(at: time.time(at: Double(x) + 0.5)) }
            let height = try column(image, at: x).reduce(0.0) { $0 + Double($1) / 255 }
            #expect(abs(height - Double(open) / most * 200) < 1.5, "At \(x)")
        }
        // What's open runs on past now, and is gone at the edge.
        let last = try column(image, at: 299)
        #expect(last.allSatisfy { $0 < 5 })
        #expect(try column(image, at: 285).contains { $0 > 100 })
    }

    @Test func isAsHighInAnyOrder() throws {
        let now = 30 * day
        let lines = many(900, until: now)
        let time = WaterTime(now: now, end: 280)
        let painter = WaterPainter(
            size: CGSize(width: 300, height: 60), scale: 2, time: time,
            height: .even(most: Double(time.peak(of: lines))), tint: .dark)
        let one = try #require(painter.picture(of: lines))
        let other = try #require(painter.picture(of: lines.reversed(), isGrey: true))
        for x in stride(from: 0, to: 600, by: 37) {
            let pairs = zip(try column(one, at: x), try column(other, at: x))
            #expect(pairs.allSatisfy { abs(Int($0) - Int($1)) < 2 })
        }
    }

    @Test func addsUpRowByRow() {
        let now = 30 * day
        let lines = many(3500, until: now)
        let time = WaterTime(now: now, end: 280)
        let painter = WaterPainter(
            size: CGSize(width: 300, height: 60), time: time,
            height: .even(most: Double(time.peak(of: lines))), tint: .light, soft: 0.001)
        let levels = painter.levels(
            of: lines, owners: lines.map { min(40, $0.group) }, among: 40, every: 10)
        #expect(levels.count == 42)
        #expect(levels[0].allSatisfy { $0 == 0 })
        for place in [0, 9, 20] {
            #expect(zip(levels, levels.dropFirst()).allSatisfy { $0[place] <= $1[place] })
            let open = lines.count { $0.isOpen(at: time.time(at: Double(place) * 10)) }
            #expect(abs((levels.last?[place] ?? 0) * Double(time.peak(of: lines)) - Double(open)) < 1.5)
        }
    }

    @Test func drawsNothingOfNothing() {
        let painter = WaterPainter(
            size: CGSize(width: 100, height: 20), time: WaterTime(now: 0, end: 90),
            height: .even(most: 0), tint: .light)
        #expect(painter.landed(of: []) == nil)
        #expect(painter.picture(of: [])?.width == 300)
    }

    // MARK: - Colours

    /// Each step is darker than the one before, and on black even the darkest can be seen.
    @Test func getsDarkerWithTime() {
        let own = [WaterTint.Ground.light, .dark, .card, .darkCard].map { WaterTint.own(hue: 26, on: $0) }
        for tint in [WaterTint.light, .dark, .bright] + own {
            let shades = (0...20).map { tint.color(at: Double($0) / 20) }.map(luminance)
            #expect(zip(shades, shades.dropFirst()).allSatisfy { $0 > $1 })
        }
        #expect((luminance(WaterTint.bright.color(at: 1)) + 0.05) / 0.05 >= 3)
        #expect(WaterTint.place(of: 60) == 0)
        #expect(WaterTint.place(of: 84 * day) == 1)
    }

    private func luminance(_ color: SIMD3<Float>) -> Double {
        let parts = [color.x, color.y, color.z].map(Double.init).map {
            $0 <= 0.04045 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * parts[0] + 0.7152 * parts[1] + 0.0722 * parts[2]
    }
}

/// The band and the strip it becomes.
struct WaterMeasuresTests {
    @Test func givesWayToTheStrip() {
        let measures = WaterMeasures()
        let first = measures.squeezed(past: -40)
        #expect(first.water == 72)
        #expect(first.bars == 18)
        #expect(first.share == 0)
        let last = measures.squeezed(past: 500)
        #expect(last.water == measures.strip)
        #expect(last.bars == 0)
        #expect(last.share == 1)
        for past in stride(from: 0.0, through: 62, by: 2) {
            let now = measures.squeezed(past: past)
            let height = now.water + now.bars + WaterMeasures.gap * (1 - now.share)
            #expect(abs(height - (measures.whole - past)) < 0.001)
        }
    }

    /// The last rows never get up to the strip, and count all the same.
    @Test func fillsTheStripOnTheWayDown() {
        let ends = ListRuler.Ends(band: 200, rows: (1...40).map { 200 + Double($0) * 80 })
        let (length, height, strip) = (3400.0, 800.0, 40.0)
        func progress(_ offset: Double) -> ListProgress {
            WaterProgress.progress(
                ScrollGeometry(
                    contentOffset: CGPoint(x: 0, y: offset), contentSize: CGSize(width: 400, height: length),
                    contentInsets: EdgeInsets(), containerSize: CGSize(width: 400, height: height)),
                ends, strip: strip)
        }
        #expect(progress(0) == ListProgress())
        let way = stride(from: 200.0, through: length - height, by: 20).map { progress($0) }
        #expect(way.allSatisfy { $0.isPast })
        #expect(zip(way, way.dropFirst()).allSatisfy { $0.count <= $1.count })
        #expect(way[0].passed(of: 40) < 3)
        #expect(way.last?.passed(of: 40) == 41, "It isn't full at the end")
    }

    @MainActor
    @Test func makesAllPicturesOfTheList() async throws {
        let start = Date.now.addingTimeInterval(-30 * 24 * 3600)
        let ids = (0..<45).map { "thr_\($0)" }
        let water = Water(
            start: start, lines: many(3500, until: 30 * day),
            groups: Dictionary(
                uniqueKeysWithValues: ids.enumerated().filter { $0.offset != 7 }.map { ($1, [$0]) }))
        let pictures = WaterPictures()
        let subject = WaterPictures.Subject(count: 1, date: .now, width: 402)
        await pictures.make(of: water, subject, order: ids)
        #expect(pictures.band?.water?.width == 1206)
        #expect(pictures.rows.count == 44)
        #expect(pictures.rows["thr_7"] == nil)
        #expect(pictures.rows.values.allSatisfy { $0.height <= 25.4 && $0.image?.width == 1110 })
        #expect((pictures.rows.values.map(\.height).max() ?? 0) > 24.9)
        let open = try #require(pictures.strip?.open)
        #expect(open.first == 0)
        #expect(open.last == water.open(at: subject.date))
        #expect(open.last == pictures.band?.open)
        #expect(open == open.sorted())

        pictures.clear()
        #expect(pictures.band == nil)
        #expect(pictures.rows.isEmpty)
    }
}
