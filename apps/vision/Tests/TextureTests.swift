import CoreGraphics
import SwiftUI
import Testing

@testable import BBVision

@Suite("What the colour in a thread's header is made of")
struct TextureTests {
    private static let kinds: [Texture?] = Texture.allCases + [nil]

    private func art(
        _ texture: Texture?, _ place: TextureArt.Place, hue: Int = 225, isDark: Bool = false,
        _ size: CGSize = CGSize(width: 90, height: 60), scale: Double = 1
    ) -> TextureArt {
        TextureArt(
            texture: texture, place: place, hue: hue, isDark: isDark, size: size, scale: scale)
    }

    /// Red, green and blue of each pixel, from 0 to 1.
    private struct Seen {
        let width, height: Int
        let parts: [SIMD3<Double>]

        init(_ art: TextureArt, _ picture: Pixels? = nil) throws {
            let image = try #require(art.image(picture))
            let pixels = try #require(
                Pixels(width: image.width, height: image.height) {
                    $0.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
                })
            (width, height) = (image.width, image.height)
            parts = (0..<width * height).map { index in
                SIMD3<Double>(pixels[index % pixels.width, index / pixels.width]) / 255
            }
        }

        func row(_ y: Int) -> ArraySlice<SIMD3<Double>> { parts[y * width..<(y + 1) * width] }
    }

    private static func light(_ colour: SIMD3<Double>) -> Double {
        let parts = (0..<3).map { index in
            let part = min(1, max(0, colour[index]))
            return part <= 0.04045 ? part / 12.92 : pow((part + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * parts[0] + 0.7152 * parts[1] + 0.0722 * parts[2]
    }

    /// Of words that let some of what's behind them through.
    private static func contrast(
        _ words: SIMD3<Double>, _ opacity: Double, on ground: SIMD3<Double>
    ) -> Double {
        let lights = [light(words * opacity + ground * (1 - opacity)), light(ground)].sorted()
        return (lights[1] + 0.05) / (lights[0] + 0.05)
    }

    @Test("A thread has the same texture for good") func isTheThreads() {
        let known: [(String, Texture)] = [
            ("thr_garden", .print), ("thr_kitchen", .ribs), ("thr_lamps", .print), ("thr_shop", .print),
        ]
        let before = Texture.moreSince - 1
        for (thread, texture) in known {
            #expect(Texture(threadID: thread, createdAt: before) == texture, "\(thread)")
            #expect(Texture(threadID: thread, createdAt: nil) == texture, "\(thread)")
        }
        let new: [(String, Texture)] = [
            ("thr_garden", .wash), ("thr_kitchen", .chalk), ("thr_lamps", .facets),
        ]
        for (thread, texture) in new {
            #expect(Texture(threadID: thread, createdAt: Texture.moreSince) == texture, "\(thread)")
        }
        let many = Dictionary(
            grouping: (0..<9000).map { Texture(threadID: "thr_\($0)", createdAt: .distantFuture) }) { $0 }
        for texture in Texture.allCases {
            #expect((880...1120).contains(many[texture]?.count ?? 0), "\(texture) isn't as frequent")
        }
    }

    @Test(
        "It's drawn the same each time, and otherwise for another thread's colour",
        arguments: Texture.allCases)
    func staysTheSame(texture: Texture) throws {
        for place in [TextureArt.Place.band(bar: 50), .sky(bar: 50), .open, .ground] {
            let art = art(texture, place)
            let first = try Seen(art)
            #expect(try Seen(art).parts == first.parts)
            #expect(try Seen(self.art(texture, place, hue: 60)).parts != first.parts)
            #expect(try Seen(self.art(nil, place)).parts != first.parts, "It has no texture")
        }
    }

    @Test("Words are legible on every spot of the ground", arguments: Texture.allCases, [false, true])
    func isLegible(texture: Texture, isDark: Bool) throws {
        for hue in stride(from: 0, to: 360, by: 15) {
            let seen = try Seen(
                art(texture, .ground, hue: hue, isDark: isDark, CGSize(width: 60, height: 150)))
            let sorted = seen.parts.sorted { Self.light($0) < Self.light($1) }
            // `Shade.softWords`, and links in the colour across from the thread's.
            let link = Oklab.screen(
                isDark ? 0.81 : 0.44, isDark ? 0.10 : 0.12, Double(SkyColours(hue: hue).across))
            for ground in [sorted[0], sorted[sorted.count - 1]] {
                let soft = Self.contrast(.init(repeating: isDark ? 1 : 0), isDark ? 0.72 : 0.66, on: ground)
                let links = Self.contrast(SIMD3<Double>(link) / 255, 1, on: ground)
                #expect(soft >= 4.5, "Soft words at \(hue): \(soft)")
                #expect(links >= 4.5, "Links at \(hue): \(links)")
            }
        }
    }

    @Test("The texture runs on below the band and ends there", arguments: Texture.allCases, [false, true])
    func fadesOut(texture: Texture, isDark: Bool) throws {
        let seen = try Seen(art(texture, .ground, isDark: isDark, CGSize(width: 90, height: 150)))
        let ground = SIMD3<Double>(Oklab.screen(isDark ? 0.165 : 0.970, isDark ? 0.014 : 0.007, 225)) / 255
        func unrest(_ rows: Range<Int>) -> Double {
            rows.map { row in
                let lights = seen.row(row).map { $0.sum() / 3 * 255 }
                return (lights.max() ?? 0) - (lights.min() ?? 0)
            }.max() ?? 0
        }
        #expect(unrest(0..<30) > 4, "There's nothing to see")
        #expect(unrest(0..<30) > unrest(80..<110))
        for colour in seen.row(149) {
            #expect(
                (colour - ground).max() * 255 < 1.6 && (ground - colour).max() * 255 < 1.6, "It has an end")
        }
    }

    @Test("Ribs go on below the band where they are in it", arguments: [402.0, 530, 1210])
    func linesUp(width: Double) throws {
        func edges(_ place: TextureArt.Place) throws -> [Int] {
            let row = try Array(Seen(art(.ribs, place, CGSize(width: width, height: 60))).row(0)).map {
                $0.sum()
            }
            let steps = (1..<row.count).map { (at: $0, by: abs(row[$0] - row[$0 - 1])) }
            let most = steps.map(\.by).max() ?? 0
            return steps.filter { $0.by > most * 0.8 }.map(\.at)
        }
        let band = try edges(.sky(bar: 50))
        #expect(band.count > 10)
        #expect(try edges(.ground) == band)
    }

    /// A white one, and one that's black and white by turns.
    private func pictures(_ art: TextureArt) throws -> [Pixels] {
        try [Double.infinity, 11].map { step in
            try #require(
                Pixels(width: art.width, height: art.height) { context in
                    context.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
                    context.fill(CGRect(x: 0, y: 0, width: art.width, height: art.height))
                    context.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1))
                    for x in stride(from: 0, to: step.isFinite ? Double(art.width) : 0, by: step * 2) {
                        context.fill(CGRect(x: x, y: 0, width: step, height: Double(art.height)))
                    }
                })
        }
    }

    /// The bar's glass spreads what's behind it and is a little lighter. That is a guess at what
    /// the system does.
    @Test("The title is legible over the brightest picture", arguments: kinds, [false, true])
    func isLegibleOverPictures(texture: Texture?, isDark: Bool) throws {
        let art = art(texture, .band(bar: 114), hue: 67, isDark: isDark, CGSize(width: 120, height: 120))
        let isPaper = texture == .print && !isDark
        let words = SIMD3<Double>(repeating: isPaper ? 0 : 1)
        let glass = isPaper ? 0.42 : 0.10
        let softness = ThreadTitle.softness(in: isPaper ? .light : .dark)
        for picture in try pictures(art) {
            let seen = try Seen(art, picture)
            for y in stride(from: 58, to: 98, by: 8) {
                for x in stride(from: 0, to: 112, by: 8) {
                    var sum = SIMD3<Double>.zero
                    for row in y..<y + 8 {
                        for column in x..<x + 8 { sum += seen.parts[row * seen.width + column] }
                    }
                    let ground = sum / 64 * (1 - glass) + glass
                    let contrast = Self.contrast(words, softness, on: ground)
                    #expect(contrast >= 4.5, "At \(x), \(y): \(contrast)")
                }
            }
            for colour in seen.parts[0..<40 * seen.width] {
                #expect(Self.contrast(words, 1, on: colour) >= 4.5, "The clock isn't legible")
            }
        }
    }

    @Test(
        "A picture stays whole, and its lower edge is made of the texture",
        arguments: [Texture.paper, .wash, .chalk, .mosaic, .facets, .knit], [false, true])
    func framesPictures(texture: Texture, isDark: Bool) throws {
        let art = art(texture, .band(bar: 0), hue: 67, isDark: isDark, CGSize(width: 120, height: 80))
        let picture = try #require(
            Pixels(width: art.width, height: art.height) {
                $0.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 1, alpha: 1))
                $0.fill(CGRect(x: 0, y: 0, width: art.width, height: art.height))
            })
        let seen = try Seen(art, picture)
        #expect(seen.parts[0..<50 * seen.width].allSatisfy { $0.z > 0.98 && $0.x < 0.02 })
        let below = SIMD3<Double>(Oklab.screen(isDark ? 0.278 : 0.921, isDark ? 0.037 : 0.027, 67)) / 255
        for colour in seen.row(79) { #expect(abs((colour - below).sum()) < 0.03, "A line is left") }
        let edge = seen.parts[60 * seen.width..<78 * seen.width]
        let left = edge.count { $0.z > 0.9 && $0.x < 0.1 }
        #expect((edge.count / 10..<edge.count * 95 / 100).contains(left), "\(left) of \(edge.count)")
    }

    @Test("A picture is darker only where it's light, and only behind the bar") func darkensLittle() throws {
        let art = art(.grain, .top, CGSize(width: 80, height: 60))
        func alpha(_ white: Double) throws -> [Double] {
            let picture = try #require(
                Pixels(width: art.width, height: art.height) {
                    $0.setFillColor(CGColor(srgbRed: white, green: white, blue: white, alpha: 1))
                    $0.fill(CGRect(x: 0, y: 0, width: art.width, height: art.height))
                })
            // Black that lets the picture through, drawn on white.
            let image = try #require(art.image(picture))
            let shown = try #require(
                Pixels(width: art.width, height: art.height) {
                    let whole = CGRect(x: 0, y: 0, width: art.width, height: art.height)
                    $0.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
                    $0.fill(whole)
                    $0.draw(image, in: whole)
                })
            return [10, 30, 59].map { 1 - Double(shown.light(40, $0)) / 255 }
        }
        #expect(try alpha(0.2).allSatisfy { $0 < 0.01 }, "It darkens a dark one")
        let bright = try alpha(1)
        #expect(bright[0] > 0.6 && bright[1] > 0.6 && bright[2] < 0.02, "\(bright)")
        #expect(self.art(.grain, .top).image() == nil, "It needs a picture")
    }

    @Test("A thread has the same outline for good, whatever its texture") func hasAnOutline() {
        let known: [(String, Outline)] = [
            ("thr_garden", .valley), ("thr_kitchen", .level), ("thr_lamps", .peakRight),
        ]
        for (thread, outline) in known { #expect(Outline(threadID: thread) == outline, "\(thread)") }
        var looks: [String: Int] = [:]
        for index in 0..<14400 {
            let id = "thr_\(index)"
            looks["\(Outline(threadID: id)) \(Texture(threadID: id, createdAt: .distantFuture))", default: 0] += 1
        }
        #expect(looks.count == Outline.allCases.count * Texture.allCases.count)
        #expect(looks.values.allSatisfy { (120...280).contains($0) }, "\(looks)")
    }

    /// Threads of one project have neighbouring colours, so that has to do.
    @Test("Outlines can be told apart where they're small", arguments: Texture.allCases, [false, true])
    func tellsThreadsApart(texture: Texture, isDark: Bool) throws {
        let seen = try Outline.allCases.map { outline in
            var art = TextureArt.tile(
                of: "thr_a", texture, hue: 225, isDark: isDark, side: 24, scale: 2)
            art.outline = outline
            let seen = try Seen(art)
            #expect((seen.width, seen.height) == (48, 48))
            return seen.parts.map(Self.light)
        }
        for one in seen.indices {
            for other in seen.indices where other > one {
                let apart = zip(seen[one], seen[other]).map { abs($0 - $1) }.reduce(0, +) / Double(48 * 48)
                #expect(apart > (isDark ? 0.02 : 0.06), "\(Outline.allCases[one]), \(Outline.allCases[other])")
            }
        }
    }

    @Test("An outline stays within its place", arguments: Outline.allCases) func staysInside(outline: Outline) {
        #expect(outline.heights.count == 9)
        let line = (0...100).map { TextureArt.height(outline.heights, at: Float($0) / 100) }
        #expect(line.allSatisfy { $0.isFinite && (0...1).contains($0) })
    }

    @Test("There's nothing to draw before the window is laid out") func needsRoom() {
        for size in [CGSize.zero, CGSize(width: 90, height: 0)] {
            for texture in Self.kinds { #expect(art(texture, .band(bar: 0), size).image() == nil) }
        }
        #expect(art(.ribs, .band(bar: 1), CGSize(width: 1, height: 1), scale: 3).image() != nil)
    }
}
