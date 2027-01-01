import SwiftUI
import Testing
import UIKit

@testable import BBVision

/// How many are open at a time: from now back to a week ago, each for an even share of it.
private let weeks: [[Int]] = [
    [2, 3, 1, 8, 40, 9, 20, 4, 2, 1, 5, 7, 4, 3], [0, 0, 9, 0, 0, 0, 30, 28, 40, 0, 0, 2, 0, 0],
    [40, 38, 40, 36, 37, 40, 39, 38, 36, 37, 38, 39, 40, 40],
    [1, 40, 1, 40, 1, 40, 1, 40, 1, 40, 1, 40, 1, 40], [1, 1, 1, 1, 2, 2, 3, 5, 8, 13, 20, 30, 35, 40],
    [40, 35, 30, 20, 13, 8, 5, 3, 2, 2, 1, 1, 1, 1], [6, 5, 7, 6, 5, 6, 7, 5, 6, 5, 7, 6, 5, 6],
    Array(repeating: 1, count: 14), [],
]

/// The water of each of those weeks, beside one other with as much as there can be.
private let waters: [WaterPart?] = {
    let step = 7.0 * 24 * 60 / 14
    var lines = [Water.Line](
        repeating: Water.Line(opened: 0, closed: .infinity, group: weeks.count), count: 40)
    for (group, week) in weeks.enumerated() {
        for (place, count) in week.enumerated() {
            let to = 8 * 24 * 60 - Double(place) * step
            // A few of them for longer, as it is.
            lines += (0..<count).map {
                Water.Line(
                    opened: to - step * (place < 13 ? 1 : 2),
                    closed: place == 0 ? .infinity : to + Double($0 % 3), group: group)
            }
        }
    }
    let ids = Dictionary(uniqueKeysWithValues: (0...weeks.count).map { ("\($0)", Set([$0])) })
    let water = Water(start: .init(timeIntervalSince1970: 0), lines: lines, groups: ids)
    return weeks.indices.map { group in
        weeks[group].isEmpty
            ? nil
            : WaterPart(
                water: water, count: 1, date: .init(timeIntervalSince1970: 8 * 24 * 3600),
                coordinators: ["\(group)"])
    }
}()
private let names = [
    "Harbor", "Q", "Web shop", "Payment tests", "Old-build-machines", "go-* modules",
    "Kilimandscharoexpeditionsplanung", "The large search index, second pass, and all that follows",
    "配送センターの再構築", "ศูนย์กระจายสินค้าใหญ่", "ميناء الشحن الكبير", "Ångström Žižkov", "🚢 Harbor 🧭", "",
]
private let sizes = [
    CGSize(width: 180, height: 104), CGSize(width: 177, height: 100), CGSize(width: 142, height: 88),
    CGSize(width: 127, height: 84), CGSize(width: 370, height: 104), CGSize(width: 370, height: 229),
]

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
        isLevel: Bool = false, _ check: (RidingName, String) throws -> Void
    ) rethrows {
        for size in sizes {
            for (week, water) in waters.enumerated() {
                for name in names {
                    let riding = RidingName(name, on: water, in: size, isLevel: isLevel)
                    try check(riding, "\(name) on \(weeks[week]) in \(size)")
                }
            }
        }
    }

    @Test func staysOnTheCardAndOffTheSign() {
        eachName { name, what in
            let size = name.surface.size
            let card = CGRect(origin: .zero, size: size)
            #expect(name.corners.allSatisfy(card.contains), "\(what)")
            let ink = name.letters.boundingRect
            guard !ink.isEmpty, !ink.isNull else { return }
            #expect(card.insetBy(dx: 3, dy: 2).contains(ink), "\(what): \(ink)")
            #expect(ink.maxX <= size.width - size.height * 0.37, "\(what): \(ink)")
        }
    }

    /// White letters can't be read on light water.
    @Test func neverStandsInTheWater() {
        for isLevel in [false, true] {
            eachName(isLevel: isLevel) { name, what in
                guard !name.letters.isEmpty else { return }
                let closest =
                    name.letters.points.map { name.surface.height(at: $0.x) - $0.y }.min() ?? 0
                #expect(closest > name.surface.size.height * 0.0125, "\(what): \(closest)")
            }
        }
    }

    /// Nor does the water come up to the sign.
    @Test func leavesTheUpperHalfFree() {
        eachName { name, what in
            let size = name.surface.size
            let top = stride(from: 0, through: size.width, by: 1).map(name.surface.height).min() ?? 0
            #expect(top >= size.height * 0.5 - 0.01, "\(what)")
            #expect((0.2...1).contains(name.lowered), "\(what): \(name.lowered)")
        }
    }

    @Test func tiltsNoFurtherThanItMay() {
        eachName { name, what in #expect(abs(name.angle.degrees) < 9.2, "\(what)") }
        eachName(isLevel: true) { name, what in #expect(name.angle == .zero, "\(what)") }
    }

    @Test func breaksALongNameInTwo() {
        let size = CGSize(width: 180, height: 104)
        let water = waters[6]
        func lines(_ name: String) -> Int { RidingName.on(water, name: name, in: size).lines }
        #expect(lines("Harbor") == 1)
        #expect(lines("Payment machines") == 2)
        #expect(lines("Old-build-machines") == 2)
        #expect(lines("Kilimandscharoexpeditionsplanung") == 1, "There's no place to break it")
        let small = RidingName.on(water, name: "Payment tests", in: size)
        #expect(small.lines == 1 && small.fontSize < RidingName.fontSize(104))
        #expect(RidingName.on(water, name: "🚢 Harbor", in: size).emoji.map(\.text) == ["🚢"])
    }
}

struct WaterSurfaceTests {
    @Test func isAsHighAsThePicture() throws {
        let water = try #require(waters[0])
        let size = CGSize(width: 180, height: 52)
        let surface = WaterSurface(of: water, in: CGSize(width: 180, height: 104), most: 52, tail: 13)
        let cut = WaterCut(part: water, size: size, tail: 13)
        let image = try #require(cut.painter(for: water.lines).picture(of: water.lines))
        let data = try #require(image.dataProvider?.data) as Data
        for x in stride(from: 10, to: 170, by: 10) {
            let filled = (0..<image.height).reduce(0.0) {
                $0 + Double(data[$1 * image.bytesPerRow + x * 4 + 3]) / 255
            }
            // Where it's steep, a point to the side is much higher.
            let near = [-1.0, 0.5, 2].map { 104 - surface.height(at: Double(x) + $0) }
            let range = (near.min() ?? 0) - 1...(near.max() ?? 0) + 1
            #expect(range.contains(filled), "At \(x): \(filled) isn't in \(range)")
        }
    }

    @Test func isAtTheFootWithoutWater() {
        let size = CGSize(width: 100, height: 40)
        let surface = WaterSurface(of: nil, in: size, most: 20)
        #expect(surface.height(at: 50) == 40)
        #expect(surface.above.boundingRect == CGRect(origin: .zero, size: size))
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
        for hue in stride(from: 0, to: 360, by: 3) {
            for isDarker in [false, true] {
                let ground = CardGround(hue: hue, isDarker: isDarker)
                for scheme in [ColorScheme.light, .dark] {
                    #expect(
                        contrast(.white, ground.shade.color(in: scheme)) >= (isDarker ? 7 : 4.8),
                        "\(hue) \(scheme) \(isDarker)")
                }
            }
        }
    }

    /// The same where there's a picture on it, or its drawing, at its lightest.
    @Test(.serialized, arguments: Texture.allCases)
    func isLegibleOnADrawing(texture: Texture) async throws {
        // The tones are the same for all. Of these three, the last one is the lightest.
        for hue in texture == .grain ? [100, 225, 340] : [340] {
            await Task.yield()
            let art = TextureArt(
                texture: texture, place: .sky(bar: 116), hue: hue, isDark: true,
                size: CGSize(width: 180, height: 104), scale: 1, outline: .peak)
            let image = try #require(art.image())
            let data = try #require(image.dataProvider?.data) as Data
            // Dots and grains are finer than a stroke, so it's the mean of a small square.
            let side = 6
            var most = 0.0
            for y in stride(from: 0, to: image.height - side, by: side) {
                for x in stride(from: 0, to: image.width - side, by: side) {
                    var sum = 0.0
                    for row in 0..<side {
                        for column in 0..<side {
                            let place = (y + row) * image.bytesPerRow + (x + column) * image.bitsPerPixel / 8
                            sum += (0..<3).reduce(0.0) { $0 + Double(data[place + $1]) } / 3
                        }
                    }
                    most = max(most, sum / Double(side * side) / 255)
                }
            }
            #expect(contrast(.white, Color(white: most)) >= 4, "\(texture) \(hue): \(most)")
        }
    }

    /// New lines, those of the last days, and the oldest.
    @Test func showsItsWaterInEveryHue() {
        for hue in stride(from: 0, to: 360, by: 15) {
            for isDarker in [false, true] {
                let ground = CardGround(hue: hue, isDarker: isDarker)
                for scheme in [ColorScheme.light, .dark] {
                    for place in [0, 0.3, 0.6, 1] {
                        let line = ground.water(in: scheme).color(at: place)
                        let color = Color(
                            red: Double(line.x), green: Double(line.y), blue: Double(line.z))
                        #expect(
                            contrast(color, ground.shade.color(in: scheme)) >= 1.5,
                            "\(hue) \(scheme) \(isDarker) \(place)")
                    }
                }
            }
        }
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

    @MainActor
    @Test func savesWhatWasShownWhenItWasLetGo() throws {
        let places = { PinPlaces($0, width: 262) }
        let drag = PinDrag()
        let last = places(3).frames[2]
        func moveToTheEnd() {
            drag.move(to: CGPoint(x: last.midX, y: last.midY), among: ["a", "b", "c"], places: places)
        }
        moveToTheEnd()
        #expect(drag.order == nil && drag.drop() == nil, "Nothing is dragged")

        _ = drag.begin("a")
        moveToTheEnd()
        #expect(drag.order == ["b", "c", "a"])
        let made = try #require(drag.drop())
        #expect(made.id == "a" && made.order == ["b", "c", "a"])
        #expect(drag.order == nil && drag.drop() == nil, "It's saved once")

        _ = drag.begin("a")
        moveToTheEnd()
        drag.leave()
        #expect(drag.order == nil && drag.drop() == nil, "It was let go elsewhere")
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

    @Test func hasTheSignOfWhatComesFirstInTheInbox() {
        let stuck = entry("s", .stuck)
        let asked = [entry("q", .question), entry("r", .ready), entry("a", .approval)]
        #expect(PinFace.Sign(asked + [stuck], hasNews: true) == .alarming)
        #expect(PinFace.Sign(asked, hasNews: true) == .asking(.approval, count: 2))
        #expect(PinFace.Sign([entry("r", .ready), entry("l", .loose)], hasNews: true) == .asking(.ready, count: 1))
        #expect(PinFace.Sign([], hasNews: true) == .news)
        #expect(PinFace.Sign([entry("l", .loose)], hasNews: false) == nil)
    }
}

#if os(iOS)
    @MainActor
    struct PinPictureTests {
        /// Draws cards of every kind, for a person to look at in the folder `BB_PICTURES`.
        @Test func drawsTheCards() async throws {
            let signs: [PinFace.Sign?] = [
                nil, .asking(.question, count: 1), .asking(.question, count: 3), .alarming, .news,
                .asking(.secret, count: 1), .asking(.question, count: 12), nil,
            ]
            let sheets = [
                ("light", ColorScheme.light, false), ("dark", .dark, false),
                ("contrast light", .light, true), ("contrast dark", .dark, true),
            ]
            // A picture doesn't wait for the water.
            let sizes = [(180, 104), (180, 104), (177, 100), (142, 88), (127, 84)]
            for index in 0..<(names.count - 1) * 5 {
                let (row, column) = index.quotientAndRemainder(dividingBy: 5)
                guard let water = waters[(row + column * 2) % 9] else { continue }
                let size = CGSize(width: sizes[column].0, height: sizes[column].1 / 2)
                for ground in [WaterTint.Ground.card, .darkCard, .dark] {
                    _ = await WaterPieces.shared.make(
                        WaterCut(
                            part: water, size: size, scale: 2,
                            tint: .own(hue: index * 47 % 360, on: ground), tail: WorkDot.margin))
                }
            }
            for (title, scheme, isPlain) in sheets {
                let view = VStack(spacing: 10) {
                    ForEach(names.dropLast().indices, id: \.self) { row in
                        HStack(spacing: 10) {
                            ForEach(0..<5) { column in
                                let index = row * 5 + column
                                let sign = signs[index % signs.count]
                                PinCard(
                                    face: PinFace(
                                        name: names[(row + column) % (names.count - 1)],
                                        hue: index * 47 % 360,
                                        water: waters[(row + column * 2) % 9],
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
