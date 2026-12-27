import SwiftUI
import Testing
import UIKit

@testable import BBVision

private let days: [[Double?]] = [
    [2, 3, 1, 8, 40, 90, 20, 4, 2, 1, 0.5, 0.7, 0.4, 0.3],
    [nil, nil, 9, nil, nil, nil, 30, 28, 40, nil, nil, 2, nil, nil],
    [90, 80, 95, 60, 70, 99, 90, 85, 60, 70, 80, 90, 95, 99],
    [0.1, 90, 0.1, 90, 0.1, 90, 0.1, 90, 0.1, 90, 0.1, 90, 0.1, 90],
    [0.2, 0.3, 0.5, 0.8, 1.2, 2, 3, 5, 8, 13, 20, 30, 50, 80],
    [80, 50, 30, 20, 13, 8, 5, 3, 2, 1.2, 0.8, 0.5, 0.3, 0.2],
    [6, 5, 7, 6, 5, 6, 7, 5, 6, 5, 7, 6, 5, 6],
    Array(repeating: 0.1, count: 14), Array(repeating: nil, count: 14), [],
]
private let names = [
    "Harbor", "Q", "Web shop", "Payment tests", "Old-build-machines", "go-* modules",
    "Kilimandscharoexpeditionsplanung", "The large search index, second pass, and all that follows",
    "配送センターの再構築", "ศูนย์กระจายสินค้าใหญ่", "ميناء الشحن الكبير", "Ångström Žižkov", "🚢 Harbor 🧭", "",
]
private let sizes = [
    CGSize(width: 180, height: 104), CGSize(width: 177, height: 100), CGSize(width: 142, height: 88),
    CGSize(width: 127, height: 84), CGSize(width: 370, height: 104), CGSize(width: 370, height: 229),
]
private let states = [Pace.State.resting, .working, .waiting(.stuck)]

extension Path {
    /// Where its parts begin and end. Letters are round between them, but not by much.
    fileprivate var points: [CGPoint] {
        var points: [CGPoint] = []
        forEach { part in
            switch part {
            case .move(let to), .line(let to), .quadCurve(let to, _), .curve(let to, _, _):
                points.append(to)
            case .closeSubpath: break
            }
        }
        return points
    }
}

struct RidingNameTests {
    private func eachName(
        isLevel: Bool = false, _ check: (RidingName, Course, String) throws -> Void
    ) rethrows {
        for size in sizes {
            for hours in days {
                for state in states {
                    let pace = Pace(id: "p", hours: hours, state: state)
                    for name in names {
                        let riding = RidingName.on(pace, name: name, in: size, isLevel: isLevel)
                        let course = Course(pace, in: size, endsAtWork: true)
                        try check(riding, course, "\(name) on \(hours) in \(size)")
                    }
                }
            }
        }
    }

    @Test func staysOnTheCardAndOffTheSign() {
        eachName { name, course, what in
            let card = CGRect(origin: .zero, size: course.size)
            #expect(name.corners.allSatisfy(card.contains), "\(what)")
            let ink = name.letters.boundingRect
            guard !ink.isEmpty, !ink.isNull else { return }
            #expect(card.insetBy(dx: 3, dy: 2).contains(ink), "\(what): \(ink)")
            #expect(ink.maxX <= course.size.width - course.size.height * 0.37, "\(what): \(ink)")
        }
    }

    @Test func cutsTheLineOnlyWhereThereIsNoRoom() {
        var places: Set<RidingName.Place> = []
        eachName { name, course, what in
            places.insert(name.place)
            guard name.place != .across, !course.isEmpty, !course.standsStill, !name.letters.isEmpty
            else { return }
            // All of it on one side, with some room between.
            let half = course.size.height * 0.0125
            let closest = name.letters.points.map {
                (name.place == .above ? 1 : -1) * (course.height(at: $0.x) - $0.y)
            }.min() ?? 0
            #expect(closest > half, "\(what): \(closest)")
        }
        #expect(places == [.above, .below, .across])
    }

    @Test func tiltsNoFurtherThanItMay() {
        eachName { name, _, what in #expect(abs(name.angle.degrees) < 9.2, "\(what)") }
        eachName(isLevel: true) { name, _, what in #expect(name.angle == .zero, "\(what)") }
    }

    @Test func breaksALongNameInTwo() {
        let size = CGSize(width: 180, height: 104)
        let pace = Pace(id: "p", hours: days[6])
        func lines(_ name: String) -> Int { RidingName.on(pace, name: name, in: size).lines }
        #expect(lines("Harbor") == 1)
        #expect(lines("Payment machines") == 2)
        #expect(lines("Old-build-machines") == 2)
        #expect(lines("Kilimandscharoexpeditionsplanung") == 1, "There's no place to break it")
        let small = RidingName.on(pace, name: "Payment tests", in: size)
        #expect(small.lines == 1 && small.fontSize < RidingName.fontSize(104))
        #expect(RidingName.on(pace, name: "🚢 Harbor", in: size).emoji.map(\.text) == ["🚢"])
    }

    /// Work starts and stops many times a day.
    @Test func staysWhereItIsWhateverTheCoordinatorIsAt() {
        let states = [
            Pace.State.resting, .working, .waiting(.stuck), .waiting(.question), .waiting(.failed),
        ]
        for size in sizes {
            for hours in days {
                for name in names {
                    // Each worked out by itself, not kept from the one before.
                    let all = states.map { state in
                        RidingName(name, on: Pace(id: "p", hours: hours, state: state), in: size)
                    }
                    #expect(all.allSatisfy { $0 == all[0] }, "\(name) on \(hours) in \(size)")
                }
            }
        }
    }
}

struct CardGroundTests {
    private func luminance(_ color: Color) -> Double {
        var parts = color.resolve(in: EnvironmentValues())
        // What's behind shows through on Apple Vision Pro: at its lightest, in a white room.
        let glass = (red: Float(85) / 255, green: Float(82) / 255, blue: Float(77) / 255)
        let share = parts.opacity
        parts = Color.Resolved(
            red: parts.red * share + glass.red * (1 - share),
            green: parts.green * share + glass.green * (1 - share),
            blue: parts.blue * share + glass.blue * (1 - share))
        return 0.2126 * Double(parts.linearRed) + 0.7152 * Double(parts.linearGreen)
            + 0.0722 * Double(parts.linearBlue)
    }

    private func contrast(_ one: Color, _ other: Color) -> Double {
        let (one, other) = (luminance(one), luminance(other))
        return (max(one, other) + 0.05) / (min(one, other) + 0.05)
    }

    @Test func isLegibleInEveryHue() {
        for degrees in stride(from: 0.0, to: 360, by: 3) {
            for isDarker in [false, true] {
                let ground = CardGround(CoverHue(degrees: degrees), isDarker: isDarker)
                for scheme in [ColorScheme.light, .dark] {
                    for shade in [ground.above, ground.below] {
                        let color = shade.color(in: scheme)
                        let what: Comment = "\(degrees) \(scheme) \(isDarker)"
                        #expect(contrast(.white, color) >= (isDarker ? 7 : 4.8), what)
                        let tint = Course.Tint.onColor
                        #expect(contrast(tint.slow.color(in: scheme), color) >= 3.4, what)
                        #expect(contrast(tint.slowest.color(in: scheme), color) >= 3, what)
                    }
                    #expect(
                        luminance(ground.above.color(in: scheme))
                            > luminance(ground.below.color(in: scheme)))
                }
            }
        }
    }

    @Test func findsTheHueOfTheUsualWheel() {
        #expect(abs(CoverHue(turn: 0).degrees - 29.2) < 0.5)
        #expect(abs(CoverHue(turn: 1.0 / 3).degrees - 142.5) < 0.5)
        #expect(abs(CoverHue(turn: 0.5).degrees - 194.8) < 0.5)
        #expect(abs(CoverHue(turn: 2.0 / 3).degrees - 264.1) < 0.5)
    }
}

struct PinPlacesTests {
    @Test func fillsTheWidthWithTheLastCard() {
        let places = PinPlaces(5, width: 370)
        #expect(places.frames.map(\.width) == [180, 180, 180, 180, 370])
        #expect(places.frames.map(\.height) == Array(repeating: 104, count: 5))
        #expect(places.height == 3 * 104 + 2 * 10)
        #expect(PinPlaces(1, width: 370).frames == [CGRect(x: 0, y: 0, width: 370, height: 104)])
        #expect(PinPlaces(0, width: 370).height == 0 && PinPlaces(3, width: 0).frames.isEmpty)
    }

    @Test func hasTheSizesOfEachDevice() {
        #expect(PinPlaces(2, width: 362).frames[0].size == CGSize(width: 177, height: 100))
        #expect(PinPlaces(2, width: 292).frames[0].size == CGSize(width: 142, height: 88))
        #expect(PinPlaces(2, width: 262).frames[0].size == CGSize(width: 127, height: 84))
        #expect(PinPlaces(7, width: 1100).frames.map(\.minY).filter { $0 == 0 }.count == 4)
    }

    @Test func staysWiderThanHighInTheLargestText() {
        for width in [262.0, 370] {
            for isSingle in [true, false] {
                let places = PinPlaces(3, width: width, scale: 3, isSingle: isSingle)
                #expect(places.frames.allSatisfy { $0.width > $0.height * 1.4 })
            }
        }
    }

    @Test func findsThePlaceUnderAFinger() {
        let places = PinPlaces(5, width: 370)
        #expect(places.index(at: CGPoint(x: 20, y: 20)) == 0)
        #expect(places.index(at: CGPoint(x: 300, y: 130)) == 3)
        #expect(places.index(at: CGPoint(x: 300, y: 900)) == 4)
        #expect(PinPlaces(0, width: 370).index(at: .zero) == nil)
    }
}

struct PinOrderTests {
    private let all = ["a", "x", "b", "y", "c"]

    @Test func goesBetweenItsNeighboursAmongAll() {
        let back = PinOrder(of: "c", in: ["a", "c", "b"], among: all)
        #expect(back == PinOrder(of: "c", in: ["a", "c"], among: all))
        #expect(back.after == "a" && back.before == "x" && back.all == ["a", "c", "x", "b", "y"])
        let first = PinOrder(of: "b", in: ["b", "a", "c"], among: all)
        #expect(first.after == nil && first.before == "a")
        let last = PinOrder(of: "a", in: ["b", "c", "a"], among: all)
        #expect(last.after == "c" && last.before == nil)
    }

    @Test func takesInOneThatIsNew() {
        let new = PinOrder(of: "n", in: ["a", "n", "b"], among: all)
        #expect(new.after == "a" && new.before == "x" && new.all.count == 6)
        #expect(PinOrder(of: "n", in: ["n"], among: []).all == ["n"])
    }

    /// What dropping a card somewhere moves, and what the server hears of it.
    @Test func goesWhereItIsDropped() throws {
        // On Apple Vision Pro, where a test can't drag.
        let places = { PinPlaces($0, width: 262) }
        let cards = ["a", "b", "c"]
        func drop(_ id: String, on index: Int, of count: Int) throws -> PinOrder {
            let frame = places(count).frames[index]
            let shown = try #require(
                PinOrder.shown(
                    id, at: CGPoint(x: frame.midX, y: frame.midY), among: cards, places: places))
            #expect(shown[index] == id && Set(shown) == Set(cards + [id]))
            return PinOrder(of: id, in: shown, among: all)
        }
        // "x" and "y" are pinned as well, but aren't coordinators.
        let last = try drop("a", on: 2, of: 3)
        #expect(last.all == ["x", "b", "y", "c", "a"] && last.after == "c" && last.before == nil)
        let first = try drop("c", on: 0, of: 3)
        #expect(first.all == ["c", "a", "x", "b", "y"] && first.after == nil && first.before == "a")
        let new = try drop("n", on: 1, of: 4)
        #expect(new.all == ["a", "n", "x", "b", "y", "c"] && new.after == "a" && new.before == "x")
        #expect(PinOrder.shown("a", at: .zero, among: cards, places: places) == cards)
    }

    @Test func asksTheServerAsWorkDoes() throws {
        let request = ThreadBoard.request(.place(after: "a", before: nil), threadID: "b")
        #expect(request.method == "PATCH" && request.path == "threads/b/pin-order")
        let body = try JSONSerialization.jsonObject(with: try #require(request.body)) as? NSDictionary
        #expect(body == ["previousThreadId": "a", "nextThreadId": NSNull()])
    }
}

struct PinSignTests {
    private func entry(_ id: String, _ kind: Attention.Entry.Kind) -> Attention.Entry {
        Attention.Entry(
            id: id, kind: kind, threadID: "harbor", projectID: "p", title: "", since: .distantPast,
            text: "")
    }

    @Test func putsQuestionsBeforeWhatStandsStill() {
        let stuck = entry("s", .stuck)
        #expect(PinFace.Sign([stuck], hasNews: true) == .alarming)
        #expect(
            PinFace.Sign([stuck, entry("q", .question), entry("k", .secret)], hasNews: true)
                == .asking(.question, count: 2))
        #expect(PinFace.Sign([], hasNews: true) == .news)
        #expect(PinFace.Sign([entry("l", .loose)], hasNews: false) == nil)
    }
}

#if os(iOS)
    @MainActor
    struct PinPictureTests {
        /// Draws cards of every kind, for a person to look at in the folder `BB_PICTURES`.
        @Test func drawsTheCards() throws {
            let signs: [PinFace.Sign?] = [
                nil, .asking(.question, count: 1), .asking(.question, count: 3), .alarming, .news,
                .asking(.secret, count: 1), .asking(.question, count: 12), nil,
            ]
            let sheets = [
                ("light", ColorScheme.light, false), ("dark", .dark, false),
                ("contrast light", .light, true), ("contrast dark", .dark, true),
            ]
            for (title, scheme, isPlain) in sheets {
                let view = VStack(spacing: 10) {
                    ForEach(names.dropLast().indices, id: \.self) { row in
                        HStack(spacing: 10) {
                            ForEach(0..<5) { column in
                                let index = row * 5 + column
                                let sign = signs[index % signs.count]
                                let state =
                                    sign == .alarming
                                    ? Pace.State.waiting(.stuck) : index % 3 == 1 ? .working : .resting
                                PinCard(
                                    face: PinFace(
                                        name: names[(row + column) % (names.count - 1)],
                                        hue: CoverHue(degrees: Double(index * 47 % 360)),
                                        pace: Pace(
                                            id: "p", hours: days[(row + column * 2) % 9], state: state),
                                        sign: sign, isWorking: index % 3 == 1),
                                    isSelected: index == 6
                                )
                                .frame(
                                    width: [180, 180, 177, 142, 127][column],
                                    height: [104, 104, 100, 88, 84][column])
                            }
                        }
                    }
                }
                .padding(16)
                .background(Shade.ground)
                .environment(\.colorScheme, scheme)
                .environment(\._colorSchemeContrast, isPlain ? .increased : .standard)
                let renderer = ImageRenderer(content: view)
                renderer.scale = 2
                let picture = try #require(renderer.uiImage?.pngData())
                guard let folder = ProcessInfo.processInfo.environment["BB_PICTURES"] else { continue }
                try picture.write(to: URL(filePath: folder).appending(path: "cards \(title).png"))
            }
        }
    }
#endif
