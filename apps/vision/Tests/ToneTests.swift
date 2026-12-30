import SwiftUI
import Testing

@testable import BBVision

@Suite("The colours of what waits and of who works")
struct ToneTests {
    @Test("are legible on both grounds of a list")
    func areLegible() {
        let shades: [(String, Shade)] = [
            ("checksRunning", .checksRunning), ("warning", .warning), ("alarming", .alarming), ("going", .going), ("link", .link),
            ("inWords", .inWords), ("pullOpen", .pullOpen), ("pullQueued", .pullQueued), ("pullDraft", .pullDraft),
        ]
        for (name, shade) in shades {
            for ground in [0xF2F2F7, 0xFFFFFF] as [UInt32] {
                #expect(Self.contrast(shade.light, Color(hex: ground)) >= 5.4, "\(name) in light")
            }
            for ground in [0x000000, 0x1C1C1E] as [UInt32] {
                #expect(Self.contrast(shade.dark, Color(hex: ground)) >= 5.4, "\(name) in dark")
            }
        }
    }

    /// In light, dark, and with Increase Contrast; on lists, on what floats over them, and on
    /// all that's in the colour of a thread, whichever that is.
    @Test("let soft words be read on every ground", arguments: [false, true])
    func haveLegibleSoftWords(isIncreased: Bool) {
        let soft = isIncreased ? Shade.softWords.increased : .softWords
        let least = isIncreased ? 9 : 6.4
        var grounds = [
            Shade(Color(hex: 0xF2F2F7), dark: .black), Shade(.white, dark: Color(hex: 0x1C1C1E)),
            Shade(.white, dark: Color(hex: 0x2C2C2E)),
            // The system's own with Increase Contrast.
            Shade(Color(hex: 0xEBEBF0), dark: Color(hex: 0x242426)), Shade(.white, dark: Color(hex: 0x363638)),
        ]
        for hue in stride(from: 0, to: 360, by: 5) {
            let sky = SkyColours(hue: hue)
            grounds += [sky.ground, sky.tint, sky.glow, sky.letter, sky.bubble]
        }
        for ground in grounds {
            #expect(Self.contrast(soft.light, on: ground.light) >= least, "\(ground) in light")
            #expect(Self.contrast(soft.dark, on: ground.dark) >= least, "\(ground) in dark")
        }
    }

    @Test("make soft words stronger with Increase Contrast, also those paler than usual")
    func areStrongerOnRequest() {
        for soft in [Shade.softWords, .softWords.opacity(0.5)] {
            #expect(Self.contrast(soft.increased.light, on: .white) > Self.contrast(soft.light, on: .white) + 0.5)
            #expect(Self.contrast(soft.increased.dark, on: .black) > Self.contrast(soft.dark, on: .black) + 0.5)
        }
        #expect(Shade.words.increased == .words)
    }

    @Test("have a dark sign on yellow, which is no colour for words")
    func standOnTheirGround() throws {
        let kinds: [Attention.Entry.Kind] = [.question, .secret, .approval, .plan, .ready]
        for kind in kinds {
            let ink = try #require(kind.shade.ink)
            #expect(kind.symbol.hasSuffix(".circle.fill"), "\(kind) has no ground")
            #expect(Self.contrast(ink.light, kind.shade.light) >= 4.5)
            #expect(Self.contrast(ink.dark, kind.shade.dark) >= 4.5)
            #expect(Self.contrast(ink.glass, kind.shade.glass) >= 4.5)
            #expect(Self.contrast(kind.shade.inWriting.light, .white) >= 4.5)
            #expect(Self.contrast(kind.shade.inWriting.dark, Color(hex: 0x1C1C1E)) >= 4.5)
        }
        #expect(kinds.dropLast().allSatisfy { $0.shade == .asking } && Attention.Entry.Kind.ready.shade != .asking)
        for kind in [Attention.Entry.Kind.stuck, .failed, .loose] {
            #expect(kind.shade.ink == nil && kind.shade.inWriting == kind.shade)
        }
    }

    /// SwiftUI made it black once, which can't be seen in dark.
    @Test("stay yellow among words", arguments: [ColorScheme.light, .dark])
    @MainActor func stayYellowAmongWords(scheme: ColorScheme) throws {
        let sign = try #require(Attention.Entry.Kind.question.drawn(for: .large, in: scheme))
        let renderer = ImageRenderer(content: Text("Harbor \(sign)").environment(\.colorScheme, scheme))
        let image = try #require(renderer.cgImage)
        var pixels = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let context = try #require(
            CGContext(
                data: &pixels, width: image.width, height: image.height, bitsPerComponent: 8,
                bytesPerRow: image.width * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        let yellow = stride(from: 0, to: pixels.count, by: 4).count {
            pixels[$0] > 200 && (120..<220).contains(pixels[$0 + 1]) && pixels[$0 + 2] < 110
        }
        #expect(yellow > 50)
        #expect(Attention.Entry.Kind.stuck.drawn(for: .large, in: scheme) == nil)
    }

    /// Of words that let some of their ground through.
    private static func contrast(_ words: Color, on ground: Color) -> Double {
        let (top, below) = (words.resolve(in: EnvironmentValues()), ground.resolve(in: EnvironmentValues()))
        func mix(_ part: KeyPath<Color.Resolved, Float>) -> Double {
            Double(top[keyPath: part] * top.opacity + below[keyPath: part] * (1 - top.opacity))
        }
        return contrast(Color(.sRGB, red: mix(\.red), green: mix(\.green), blue: mix(\.blue)), ground)
    }

    static func contrast(_ one: Color, _ other: Color) -> Double {
        let lights = [one, other].map(light).sorted()
        return (lights[1] + 0.05) / (lights[0] + 0.05)
    }

    private static func light(_ color: Color) -> Double {
        let parts = color.resolve(in: EnvironmentValues())
        return 0.2126 * Double(parts.linearRed) + 0.7152 * Double(parts.linearGreen) + 0.0722
            * Double(parts.linearBlue)
    }
}
