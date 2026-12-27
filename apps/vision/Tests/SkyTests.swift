import SwiftUI
import Testing

@testable import BBVision

@Suite("What a thread looks like")
struct SkyTests {
    private static let hues = 0..<360

    /// Each pair of words and ground there is, in light and dark.
    /// Not as this device has them: glass has no colour of its own to measure.
    private func pairs(_ hue: Int, _ scheme: ColorScheme) -> [(String, Color, Color)] {
        let sky = SkyColours(hue: hue)
        let words = Color(white: scheme == .dark ? 1 : 0)
        func shade(_ shade: Shade) -> Color { scheme == .dark ? shade.dark : shade.light }
        return [
            ("words on ground", words, shade(sky.ground)), ("words on tint", words, shade(sky.tint)),
            ("words on bubble", words, shade(sky.bubble)),
            ("ink on tint", shade(sky.ink), shade(sky.tint)),
            ("ink on ground", shade(sky.ink), shade(sky.ground)),
            ("main button", shade(sky.onMain), shade(sky.main)),
            ("link on ground", shade(.link), shade(sky.ground)),
            ("link on bubble", shade(.inWords), shade(sky.bubble)),
            ("asking on tint", shade(.asking), shade(sky.tint)),
            ("alarming on tint", shade(.alarming), shade(sky.tint)),
            ("added on tint", shade(.pullOpen), shade(sky.tint)),
        ]
    }

    @Test("Words are legible in every colour") func isLegible() {
        for scheme in [ColorScheme.light, .dark] {
            var least: [String: Double] = [:]
            for hue in Self.hues {
                for (name, words, ground) in pairs(hue, scheme) {
                    least[name] = min(least[name] ?? 99, ToneTests.contrast(words, ground))
                }
            }
            for (name, contrast) in least {
                #expect(contrast >= 4.5, "\(name), \(scheme): \(contrast)")
            }
        }
    }

    @Test("A colour keeps its hue within what a screen shows") func staysInRange() {
        for hue in stride(from: 0, to: 360, by: 15) {
            let colour = SkyColours(hue: hue).hills[1].light.resolve(in: EnvironmentValues())
            let parts = [colour.linearRed, colour.linearGreen, colour.linearBlue].map(Double.init)
            #expect(parts.allSatisfy { (0...1).contains($0) })
            let shown = Oklab.hue(
                red: Double(colour.red), green: Double(colour.green), blue: Double(colour.blue))
            let off = abs(shown - hue)
            #expect(min(off, 360 - off) <= 2, "\(hue) became \(shown)")
        }
        #expect(SkyColours(hue: -15) == SkyColours(hue: 345))
    }

    /// The numbers are those of bb-decisions, whose tests have the same.
    @Test("A name has the plugin's colour") func hasTheHueOfItsName() {
        #expect(["Garden", "Kitchen", "Web shop", "Ünï"].map(Cover.hue) == [21, 249, 350, 21])
        #expect(Cover.hue(100, within: "thr_garden") == 130)
        #expect(Cover.hue(350, within: "thr_garden") == 20)
        #expect(Set((0..<40).map { Cover.hue(100, within: "thr_\($0)") }) == [70, 85, 100, 115, 130])
        let alone = Cover(threadID: "thr_a", name: "Web shop", isAlone: true)
        #expect(alone.hue == Cover.hue(of: "Web shop"))
        #expect(!alone.isByHand)
    }

    @Test("Pictures fill the header without lying over each other", arguments: 1...6)
    func tilesFit(count: Int) {
        fit(count, in: CGSize(width: 402, height: Tiles.height(count, width: 402)))
        // Between an iPad's sidebars, and in a wide window.
        fit(count, in: CGSize(width: 530, height: 388))
        fit(count, in: CGSize(width: 1100, height: 370))
    }

    private func fit(_ count: Int, in size: CGSize) {
        let whole = CGRect(origin: .zero, size: size)
        let frames = Tiles.frames(count, in: size)
        #expect(frames.count == count)
        for (index, frame) in frames.enumerated() {
            #expect(whole.insetBy(dx: -0.01, dy: -0.01).contains(frame))
            for other in frames[(index + 1)...] {
                let shared = frame.intersection(other)
                #expect(shared.isNull || shared.width * shared.height < 0.01)
            }
            // The first is the largest.
            #expect(frame.width * frame.height <= frames[0].width * frames[0].height + 0.01)
        }
        let filled = frames.map { $0.width * $0.height }.reduce(0, +)
        #expect(filled > whole.width * whole.height * 0.98)
    }

    @Test("A band shows its picture, darker at the top") func drawsTheBand() async throws {
        let size = CGSize(width: 300, height: 300)
        let picture = UIGraphicsImageRenderer(size: size).pngData { context in
            for (row, colour) in [UIColor.red, .green, .blue].enumerated() {
                colour.setFill()
                context.fill(CGRect(x: 0, y: Double(row) * 100, width: 300, height: 100))
            }
        }
        let band = try #require(
            await SkyArt.band(picture, size: CGSize(width: 100, height: 100), scale: 1)?.cgImage)
        #expect((band.width, band.height) == (100, 100))
        // From the picture's upper part to its lower one.
        let (top, middle, bottom) = try (Self.colour(band, 4), Self.colour(band, 48), Self.colour(band, 96))
        #expect(top[0] > top[1] && top[0] > top[2], "\(top)")
        #expect(middle[1] > middle[0] && middle[1] > middle[2], "\(middle)")
        #expect(bottom[2] > bottom[0] && bottom[2] > bottom[1], "\(bottom)")
        #expect(top[0] < 170, "It's no darker there")
        #expect(await SkyArt.band(Data(), size: size, scale: 1) == nil)
    }

    private static func colour(_ image: CGImage, _ y: Int) throws -> [Int] {
        let pixel = try #require(image.cropping(to: CGRect(x: image.width / 2, y: y, width: 1, height: 1)))
        var parts = [UInt8](repeating: 0, count: 4)
        let context = try #require(
            CGContext(
                data: &parts, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(pixel, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return parts.prefix(3).map(Int.init)
    }

    @Test("Hills are high where it worked, and there without any news") func drawsHills() {
        let layer = Hills.layers[0]
        let turns = Cover.Turns(from: 0, step: 1, counts: [0, 0, 0, 0, 0, 0, 0, 0, 0, 9])
        let heights = Hills.heights(turns, layer)
        #expect(heights.firstIndex(of: heights.max() ?? 0) ?? 0 > heights.count * 3 / 4)
        for turns in [nil, Cover.Turns(from: 0, step: 1, counts: []), .init(from: 0, step: 1, counts: [0])] {
            for layer in Hills.layers {
                let heights = Hills.heights(turns, layer)
                #expect(heights.allSatisfy { $0.isFinite && (0...1).contains($0) })
                #expect(abs((heights.max() ?? 0) - layer.foot - layer.rise) < 0.001)
            }
        }
    }

    @Test("The first thing there's to do is the button") func choosesTheStep() throws {
        let site = try #require(URL(string: "https://example.com/lamps/shop"))
        let page = Showpiece(id: "a#0", entryID: "a", title: "Plan", symbol: "macwindow")
        let changes = ThreadFacts.Changes(files: 2, insertions: 10, deletions: 3)
        #expect(
            HeaderStep(pulls: [], page: page, changes: changes, issues: 2, site: site) == .page(page))
        #expect(HeaderStep(pulls: [], page: nil, changes: changes, issues: 2, site: site) == .changes)
        #expect(
            HeaderStep(pulls: [], page: nil, changes: .init(), issues: 2, site: site)?.title == "Issues")
        #expect(
            HeaderStep(pulls: [], page: nil, changes: nil, issues: 0, site: site) == .site(site))
        #expect(HeaderStep(pulls: [], page: nil, changes: nil, issues: 0, site: nil) == nil)
        #expect(HeaderFacts().line == nil)
    }

    @Test("Its pictures lead to the details if all are there") func leadsToPictures() {
        #expect(HeaderFacts(pictures: 3, listed: 3).leadsToPictures)
        #expect(!HeaderFacts(pictures: 14, listed: 3).leadsToPictures)
        #expect(!HeaderFacts().leadsToPictures)
    }

    @Test("Reads what the plugin says") func readsCovers() throws {
        struct Answer: Decodable { let covers: [Cover] }
        let json = """
            {"covers":[{"threadId":"thr_a","hue":52,"hueFrom":"picture","total":14,
              "pictures":[{"hash":"ab12","width":900,"height":600,"from":"user"}],
              "turns":{"from":1,"step":2.5,"counts":[1,0,3]},"later":true},
             {"threadId":"thr_b","hue":7,"hueFrom":"name","pictures":[],"total":null,"turns":null}]}
            """
        let covers = try JSONDecoder().decode(Answer.self, from: Data(json.utf8)).covers
        #expect(covers[0].pictures.first?.hash == "ab12")
        #expect(covers[0].turns?.counts == [1, 0, 3])
        #expect(covers[1].total == nil)
        #expect(try JSONDecoder().decode([Cover].self, from: JSONEncoder().encode(covers)) == covers)
    }
}
