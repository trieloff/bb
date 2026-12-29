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
