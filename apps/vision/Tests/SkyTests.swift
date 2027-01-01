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
        let own = sky.accents()
        let words = Color(white: scheme == .dark ? 1 : 0)
        func shade(_ shade: Shade) -> Color { scheme == .dark ? shade.dark : shade.light }
        let signs: [(String, Shade)] = [
            ("alarming", .alarming), ("going", .going), ("news", .news),
            ("letters", sky.onTile),
        ]
        return signs.map { ("\($0) on tile", shade($1), shade(sky.tile)) } + [
            ("words on ground", words, shade(sky.ground)), ("words on tint", words, shade(sky.tint)),
            ("words on bubble", words, shade(sky.bubble)),
            ("ink on tint", shade(sky.ink), shade(sky.tint)),
            ("ink on ground", shade(sky.ink), shade(sky.ground)),
            ("words on letter", words, shade(sky.letter)),
            ("ink on letter", shade(sky.ink), shade(sky.letter)),
            ("link on letter", shade(own.inWords), shade(sky.letter)),
            ("main button", shade(sky.onMain), shade(sky.main)),
            ("link on ground", shade(own.link), shade(sky.ground)),
            ("link on tint", shade(own.link), shade(sky.tint)),
            ("link on bubble", shade(own.inWords), shade(sky.bubble)),
            ("link on paper", shade(own.link), scheme == .dark ? Color(hex: 0x1C1C1E) : .white),
            ("link on its button", shade(own.link), Self.over(shade(own.linkGround), shade(sky.ground))),
            ("code on ground", shade(own.inWords), Self.over(shade(own.linkGround), shade(sky.ground))),
            ("code on bubble", shade(own.inWords), Self.over(shade(own.linkGround), shade(sky.bubble))),
            ("code on letter", shade(own.inWords), Self.over(shade(own.linkGround), shade(sky.letter))),
            ("copied code", shade(.onWords), shade(own.inWords)),
            ("arrow that sends", .white, shade(own.suggestion)),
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

    /// As the thread another one belongs to is, in that one's header.
    @Test("A thread's name is legible on the ground of any other") func isLegibleElsewhere() {
        for scheme in [ColorScheme.light, .dark] {
            for (own, other) in Self.hues.flatMap({ own in stride(from: 0, to: 360, by: 30).map { (own, $0) } }) {
                let (ink, tint) = (SkyColours(hue: own).ink, SkyColours(hue: other).tint)
                let contrast =
                    scheme == .dark
                    ? ToneTests.contrast(ink.dark, tint.dark) : ToneTests.contrast(ink.light, tint.light)
                #expect(contrast >= 4.5, "\(own) on \(other), \(scheme): \(contrast)")
            }
        }
    }

    /// As dark as elsewhere, and links in it stay links.
    @Test("A question is legible on its band in every colour") func isLegibleOnItsBand() {
        for scheme in [ColorScheme.light, .dark] {
            func shade(_ shade: Shade) -> Color { scheme == .dark ? shade.dark : shade.light }
            for hue in Self.hues {
                let sky = SkyColours(hue: hue)
                let band = shade(sky.band)
                #expect(ToneTests.contrast(shade(.words), band) >= 7, "\(hue), \(scheme)")
                #expect(ToneTests.contrast(shade(sky.accents().inWords), band) >= 4.5, "\(hue), \(scheme)")
            }
        }
    }

    /// On all that it lies on, in light and dark also where this device has glass. With Increase
    /// Contrast it's the same.
    @Test("The line at a thread's edge is seen in every colour") func isSeenAtTheEdge() {
        for scheme in [ColorScheme.light, .dark] {
            func shade(_ shade: Shade) -> Color { scheme == .dark ? shade.dark : shade.light }
            let chosen = scheme == .dark ? Color.white.opacity(0.14) : .black.opacity(0.07)
            for hue in Self.hues {
                let sky = SkyColours(hue: hue)
                let line = shade(sky.strip)
                let paper: Color = scheme == .dark ? Color(hex: 0x1C1C1E) : .white
                let lists: Color = scheme == .dark ? .black : Color(hex: 0xF2F2F7)
                let grounds =
                    [paper, lists].flatMap { [$0, Self.over(chosen, $0)] }
                    + [sky.ground, sky.glow, sky.letter].map(shade)
                for ground in grounds {
                    let contrast = ToneTests.contrast(line, ground)
                    #expect(contrast >= 3, "\(hue), \(scheme): \(contrast)")
                }
            }
        }
    }

    /// One that's partly clear on another.
    private static func over(_ top: Color, _ bottom: Color) -> Color {
        let (top, bottom) = (top.resolve(in: EnvironmentValues()), bottom.resolve(in: EnvironmentValues()))
        let share = Double(top.opacity)
        func mix(_ part: KeyPath<Color.Resolved, Float>) -> Double {
            Double(top[keyPath: part]) * share + Double(bottom[keyPath: part]) * (1 - share)
        }
        return Color(.sRGB, red: mix(\.red), green: mix(\.green), blue: mix(\.blue))
    }

    /// Glass is as light as the room behind it. This is about what the simulator's rooms make
    /// of it, and there the app's own links are no more legible.
    @Test("Links are legible on glass in every colour") func isLegibleOnGlass() {
        for hue in Self.hues {
            let sky = SkyColours(hue: hue)
            for ground in [0.11, 0.24] {
                let ground = Color(white: ground)
                for under in [ground, Self.over(sky.bubble.glass, ground), Self.over(sky.letter.glass, ground)] {
                    let link = ToneTests.contrast(sky.accents().inWords.glass, under)
                    #expect(link >= 4.5 && link > ToneTests.contrast(Shade.inWords.glass, under), "\(hue): \(link)")
                }
                let tile = Self.over(sky.tile.glass, ground)
                #expect(ToneTests.contrast(sky.onTile.glass, tile) >= 4.5, "letters, \(hue)")
            }
            #expect(ToneTests.contrast(.white, sky.accents().suggestion.glass) >= 4.5, "arrow, \(hue)")
        }
    }

    @Test("Increase Contrast makes links and buttons stronger") func isStronger() {
        for hue in Self.hues {
            let sky = SkyColours(hue: hue)
            let strong = sky.accents(isStrong: true)
            for contrast in [
                ToneTests.contrast(strong.link.light, sky.bubble.light),
                ToneTests.contrast(strong.link.dark, sky.bubble.dark),
                ToneTests.contrast(.white, strong.suggestion.light),
                ToneTests.contrast(.white, strong.suggestion.dark),
            ] { #expect(contrast >= 7, "\(hue): \(contrast)") }
        }
    }

    /// Red, amber and green say how something stands.
    @Test("What one can act on never looks like an error or a success") func keepsMeanings() {
        func hue(_ colour: Color) -> Int {
            let parts = colour.resolve(in: EnvironmentValues())
            return Oklab.hue(red: Double(parts.red), green: Double(parts.green), blue: Double(parts.blue))
        }
        func apart(_ one: Int, _ other: Int) -> Int {
            let way = abs(one - other) % 360
            return min(way, 360 - way)
        }
        let meanings: [Shade] = [.asking, .checksRunning, .warning, .alarming, .going, .pullOpen, .hangUp]
        for own in Self.hues {
            let sky = SkyColours(hue: own)
            let accents = sky.accents()
            for shade in [accents.link, accents.suggestion, sky.main] {
                for (colour, meant) in [(shade.light, meanings.map(\.light)), (shade.dark, meanings.map(\.dark))] {
                    let shown = hue(colour)
                    for meaning in meant.map(hue) {
                        #expect(apart(shown, meaning) >= 38, "\(own) has \(shown), and \(meaning) means something")
                    }
                }
            }
            #expect(apart(sky.across, own) >= 65, "\(sky.across) is no contrast to \(own)")
        }
        // Straight across where that's free, and otherwise a little further.
        #expect([52, 90, 120, 164].map { SkyColours(hue: $0).across } == [232, 270, 300, 344])
        #expect([210, 243].map { SkyColours(hue: $0).across } == [345, 345], "Red")
        #expect([330, 0].map { SkyColours(hue: $0).across } == [215, 215], "Green")
    }

    @Test("The app's blue gives way in a thread, and only there") func givesWay() {
        let own = SkyColours(hue: 52).accents()
        var environment = EnvironmentValues()
        #expect(Shade.link.resolve(in: environment) == Shade.link.color(in: .light))
        environment.accents = own
        #expect(Shade.link.resolve(in: environment) == own.link.color(in: .light))
        #expect(Shade.suggestion.resolve(in: environment) == own.suggestion.color(in: .light))
        #expect(Shade.link.opacity(0.5).resolve(in: environment) == own.link.color(in: .light).opacity(0.5))
        for shade in [Shade.asking, .alarming, .going, .news, .pullOpen, .words] {
            #expect(shade.resolve(in: environment) == shade.color(in: .light))
        }
    }

    @Test("A colour that comes late fades in, and another thread's is there at once")
    @MainActor func fadesIn() {
        let (look, board) = (SkyLook(), ThreadBoard())
        let one = ThreadReference(profileID: "p", threadID: "thr_a", projectID: "proj_a")
        let other = ThreadReference(profileID: "p", threadID: "thr_b", projectID: "proj_a")
        _ = look.cover(of: one, on: board)
        #expect(!look.fades)
        _ = look.cover(of: one, on: board)
        #expect(look.fades)
        _ = look.cover(of: other, on: board)
        #expect(!look.fades)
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
        #expect(["Garden", "Kitchen", "Web shop", "Ünï"].map(ThreadLook.hue) == [21, 249, 350, 21])
        #expect(ThreadLook.hue(100, within: "thr_garden") == 130)
        #expect(ThreadLook.hue(350, within: "thr_garden") == 20)
        #expect(Set((0..<40).map { ThreadLook.hue(100, within: "thr_\($0)") }) == [70, 85, 100, 115, 130])
        let alone = Cover(threadID: "thr_a", name: "Web shop", isAlone: true)
        #expect(alone.hue == ThreadLook.hue(of: "Web shop"))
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
        let shown = CGSize(width: 100, height: 100)
        let art = TextureArt(
            texture: .grain, place: .band(bar: 60), hue: 225, isDark: false, size: shown, scale: 1)
        let band = try #require(await SkyArt.image(art, of: [(.band("a", shown), picture)])?.cgImage)
        #expect((band.width, band.height) == (100, 100))
        // From the picture's upper part to its lower one.
        let (top, middle, bottom) = try (Self.colour(band, 4), Self.colour(band, 50), Self.colour(band, 76))
        #expect(top[0] > top[1] && top[0] > top[2], "\(top)")
        #expect(middle[1] > middle[0] && middle[1] > middle[2], "\(middle)")
        #expect(bottom[2] > bottom[0] && bottom[2] > bottom[1], "\(bottom)")
        #expect(middle[1] < 170, "It's no darker there")
        #expect(await SkyArt.image(art, of: [(.band("a", shown), Data())]) == nil)

        // Two of an open header's, one above the other.
        let tiles = [0.0, 50].map {
            SkyArt.Tile(hash: "a", frame: CGRect(x: 0, y: $0, width: 100, height: 50))
        }
        var bare = art
        bare.texture = nil
        bare.place = .band(bar: 0)
        let both = try #require(await SkyArt.image(bare, of: tiles.map { ($0, picture) })?.cgImage)
        for y in [25, 75] {
            let colour = try Self.colour(both, y)
            #expect(colour[1] > 200 && colour[0] < 60 && colour[2] < 60, "\(y): \(colour)")
        }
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
              "pictures":[{"hash":"ab12","width":900,"height":600,"from":"user"},
                {"hash":"cd34","width":900,"height":600,"from":"readme"}],"languages":[{"name":"swift","share":0.8},{"name":"text","share":0.2}],
              "turns":{"from":1,"step":2.5,"counts":[1,0,3]},"later":true},
             {"threadId":"thr_b","hue":7,"hueFrom":"name","pictures":[],"total":null,"turns":null}]}
            """
        let covers = try JSONDecoder().decode(Answer.self, from: Data(json.utf8)).covers
        #expect(covers[0].pictures.map(\.hash) == ["ab12", "cd34"])
        #expect(covers[0].own.map(\.hash) == ["ab12"], "A project's stands for all its threads")
        #expect(covers[1].total == nil && covers[1].languages == nil)
        #expect(covers[0].languages?.shares.map(\.language) == [.swift, .text])
        #expect(try JSONDecoder().decode([Cover].self, from: JSONEncoder().encode(covers)) == covers)
    }
}
