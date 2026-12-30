import SwiftUI

/// A colour that differs between light, dark, and the glass of Apple Vision Pro.
struct Shade: ShapeStyle, Equatable {
    let light: Color
    let dark: Color
    let glass: Color
    /// What it's for, if a thread has a colour of its own for that.
    private var accent: Accent?
    /// Instead of it with Increase Contrast, light, dark and on glass.
    private var strong: [Color]?

    private struct Accent: Equatable {
        let role: KeyPath<Accents, Shade> & Sendable
        var opacity = 1.0
    }

    init(_ light: Color, dark: Color, glass: Color? = nil) {
        self.light = light
        self.dark = dark
        self.glass = glass ?? dark
    }

    init(_ always: Color) { self.init(always, dark: always) }

    /// The same, but in a thread it's as `role` has it there.
    fileprivate func following(_ role: KeyPath<Accents, Shade> & Sendable) -> Self {
        var shade = self
        shade.accent = Accent(role: role)
        return shade
    }

    /// With Increase Contrast it's as here, as the system's own greys are stronger then.
    fileprivate func stronger(_ light: Color, dark: Color, glass: Color) -> Self {
        var shade = self
        shade.strong = [light, dark, glass]
        return shade
    }

    func resolve(in environment: EnvironmentValues) -> Color {
        let shade = environment.colorSchemeContrast == .increased ? increased : self
        return shade.color(in: environment.colorScheme, environment.accents)
    }

    /// As it is with Increase Contrast.
    var increased: Self {
        guard let strong else { return self }
        var shade = Self(strong[0], dark: strong[1], glass: strong[2])
        shade.accent = accent
        return shade
    }

    func color(in scheme: ColorScheme, _ accents: Accents?) -> Color {
        guard let accent, let accents else { return color(in: scheme) }
        let own = accents[keyPath: accent.role].color(in: scheme)
        return accent.opacity == 1 ? own : own.opacity(accent.opacity)
    }

    /// As it is outside of a thread.
    func color(in scheme: ColorScheme) -> Color {
        #if os(visionOS)
            glass
        #else
            scheme == .dark ? dark : light
        #endif
    }

    func opacity(_ opacity: Double) -> Self {
        var shade = Self(
            light.opacity(opacity), dark: dark.opacity(opacity), glass: glass.opacity(opacity))
        shade.accent = accent.map { .init(role: $0.role, opacity: $0.opacity * opacity) }
        shade.strong = strong?.map { $0.opacity(opacity) }
        return shade
    }
}

/// What the app has its own blue for, in the colours of a thread.
struct Accents: Equatable, Sendable {
    /// Behind the suggestion and the arrow that sends, with white on it.
    let suggestion: Shade
    /// Words one can tap.
    let link: Shade
    let linkGround: Shade
    /// Code and links among other words.
    let inWords: Shade
}

extension EnvironmentValues {
    /// Those of the thread it's in; nil outside of one, where the app has its own.
    @Entry var accents: Accents?
}

extension Color {
    init(hex: UInt32) {
        self.init(
            .sRGB, red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255,
            blue: Double(hex & 255) / 255)
    }

    /// From #RRGGBB.
    init?(code: String) {
        guard code.hasPrefix("#"), code.count == 7, let hex = UInt32(code.dropFirst(), radix: 16)
        else { return nil }
        self.init(hex: hex)
    }
}

/// The colours of what waits and of who works, each legible on its ground.
extension Shade {
    static let words = Shade(.black, dark: .white)
    /// Second lines, times and all other words that stand back. The system's `.secondary` is
    /// too pale for words in light, and only for signs.
    static let softWords = Shade(
        .black.opacity(0.66), dark: .white.opacity(0.72), glass: .white.opacity(0.86)
    ).stronger(.black.opacity(0.8), dark: .white.opacity(0.88), glass: .white.opacity(0.95))
    static let hairline = Shade(
        .black.opacity(0.12), dark: .white.opacity(0.16), glass: .white.opacity(0.2))
    static let hollow = Shade(
        .black.opacity(0.07), dark: .white.opacity(0.14), glass: .white.opacity(0.16))
    /// Behind cards, and cards themselves, in the colours the system's lists have.
    #if os(iOS)
        static let ground = Shade(Color(uiColor: .systemGroupedBackground))
        static let paper = Shade(Color(uiColor: .secondarySystemGroupedBackground))
    #else
        static let ground = Shade(Color(hex: 0xF2F2F7), dark: .black, glass: .clear)
        static let paper = Shade(
            .white, dark: Color(hex: 0x1C1C1E), glass: .white.opacity(0.085))
    #endif

    /// Only for what asks, and only as a ground: `signed(in:)` puts its sign on it.
    static let asking = Shade(Color(hex: 0xFFB02E))
    /// What could start and nobody waits for, also a ground.
    static let ready = Shade(
        Color(hex: 0xFFE6B8), dark: Color(hex: 0x3B2A0C), glass: Color(hex: 0x4A3817))
    /// Checks that still run, in GitHub's dark orange.
    static let checksRunning = Shade(
        Color(hex: 0xA04800), dark: Color(hex: 0xE8782E), glass: Color(hex: 0xFFB27A))
    /// Something didn't work or is nearly full, but nothing is broken.
    static let warning = Shade(
        Color(hex: 0xA04800), dark: Color(hex: 0xFFB340), glass: Color(hex: 0xFFC970))
    static let alarming = Shade(
        Color(hex: 0xB81A14), dark: Color(hex: 0xFF7B73), glass: Color(hex: 0xFFB3AE))
    static let going = Shade(
        Color(hex: 0x006B52), dark: Color(hex: 0x5AD8B4), glass: Color(hex: 0x7DEBCD))

    /// On `alarming` and `going` as a ground.
    static let onSign = Shade(.white, dark: Color(hex: 0x1D1200))

    // The app's own colour is the blue of its icon. `AccentColor`, for what the system
    // draws, lies between the two that are here for dark.

    /// Behind the suggestion, with white on it.
    static let suggestion = Shade(Color(hex: 0x0C6CB0), dark: Color(hex: 0x2279B8))
        .following(\.suggestion)
    /// Words one can tap.
    static let link = news.following(\.link)
    /// Says that there's something new, which looks the same in every thread.
    static let news = Shade(Color(hex: 0x0B5E9B), dark: Color(hex: 0x79BDF0), glass: .white)
    static let linkGround = Shade(
        Color(hex: 0x0C6CB0).opacity(0.12), dark: Color(hex: 0x5AAEEB).opacity(0.26),
        glass: Color(hex: 0x6CB8F0).opacity(0.3)
    ).following(\.linkGround)
    /// Code and links among other words.
    static let inWords = Shade(
        Color(hex: 0x0B5E9B), dark: Color(hex: 0x79BDF0), glass: Color(hex: 0xA9D6F7)
    ).following(\.inWords)
    /// On `inWords` as a ground.
    static let onWords = Shade(.white, dark: .black)

    /// Pull requests, as GitHub colours them.
    static let pullOpen = Shade(
        Color(hex: 0x17702F), dark: Color(hex: 0x3FB950), glass: Color(hex: 0x86EB95))
    static let pullQueued = Shade(
        Color(hex: 0x855700), dark: Color(hex: 0xC69026), glass: Color(hex: 0xE6C37A))
    static let pullMerged = Shade(
        Color(hex: 0x8250DF), dark: Color(hex: 0xB08CFF), glass: Color(hex: 0xD9C6FF))
    static let pullDraft = Shade(
        Color(hex: 0x59636E), dark: Color(hex: 0x9AA4AF), glass: Color(hex: 0xD5DAE0))
}

/// Talking with bb, which is dark everywhere.
extension Shade {
    static let talkGround = Shade(
        Color(hex: 0x06121C), dark: Color(hex: 0x06121C), glass: .black.opacity(0.5))
    static let talkBar = Shade(Color(hex: 0x0E2438))
    static let talkEdge = Shade(Color(hex: 0x79BDF0)).opacity(0.35)
    static let talkWords = Shade(Color(hex: 0xD3E9FA))
    static let hangUp = Shade(Color(hex: 0xD93025))
}

/// How loud a card is: plain in the app, and louder on the Home Screen. A sign and
/// words always say the same, so that it also works where there is no colour.
enum Tone: Sendable {
    /// Nothing that waits for an answer.
    case plain
    /// Ready, and nobody waits.
    case pale
    /// Asks something.
    case orange
    /// Stands still.
    case red
    /// On a tinted Home Screen, where only light and dark are left.
    case tinted

    private static let ink = Color(hex: 0x1D1200)

    var ground: Shade {
        switch self {
        case .plain: .paper
        case .orange: .asking
        case .pale: .ready
        case .red: Shade(Color(hex: 0xB3142A))
        case .tinted: Shade(.white.opacity(0.16))
        }
    }

    var words: Shade {
        switch self {
        case .plain: .words
        case .orange: Shade(Self.ink)
        case .pale: Shade(Self.ink, dark: Color(hex: 0xFFE0A6), glass: Color(hex: 0xFFE3AF))
        case .red, .tinted: Shade(.white)
        }
    }

    var softWords: Shade { self == .plain ? .softWords : words.opacity(0.8) }

    /// Behind the suggested button on the card, and what it says.
    var mainGround: Shade {
        switch self {
        // In the colour of the thread that asks.
        case .plain, .orange, .pale: .suggestion
        case .red, .tinted: Shade(.white)
        }
    }

    var mainWords: Shade {
        switch self {
        case .plain, .orange, .pale: Shade(.white)
        case .red: Shade(Color(hex: 0xA01024))
        case .tinted: Shade(Color(hex: 0x23202E))
        }
    }

    /// Behind the other buttons, which say what they say in `words`.
    var otherGround: Shade {
        switch self {
        case .plain: .hollow
        case .orange: Shade(.white.opacity(0.5))
        case .pale:
            Shade(.white.opacity(0.55), dark: .white.opacity(0.14), glass: .white.opacity(0.16))
        case .red, .tinted: Shade(.white.opacity(0.2))
        }
    }
}

extension Attention.Entry.Kind {
    var symbol: String {
        switch self {
        case .stuck, .failed: "exclamationmark.triangle.fill"
        case .question: "questionmark.circle.fill"
        case .secret: "key.circle.fill"
        case .approval: "hand.raised.circle.fill"
        case .plan: "list.bullet.circle.fill"
        case .ready: "play.circle.fill"
        case .loose: "checklist"
        }
    }

    /// Without a circle of its own, for inside of one.
    var bareSymbol: String {
        switch self {
        case .question: "questionmark"
        case .secret: "key.fill"
        case .approval: "hand.raised.fill"
        case .plan: "list.bullet"
        case .ready: "play.fill"
        case .stuck, .failed, .loose: symbol
        }
    }

    var tone: Tone {
        switch self {
        case .stuck, .failed: .red
        case .question, .secret, .approval, .plan: .orange
        case .ready: .pale
        case .loose: .plain
        }
    }

    /// Its colour where it isn't on a card of its own.
    var shade: Shade {
        switch tone {
        case .red: .alarming
        case .orange, .pale: tone.ground
        case .plain, .tinted: .softWords
        }
    }

    /// What the sign says, for who can't see it.
    var spoken: String {
        switch self {
        case .stuck: "Stuck"
        case .failed: "Failed"
        case .question: "Question"
        case .secret: "Needs a key"
        case .approval: "Asks first"
        case .plan: "Plan"
        case .ready: "Next step"
        case .loose: Word.forYou
        }
    }
}

extension Shade {
    /// What stands on it, if it's a ground and no colour for words and signs.
    var ink: Shade? {
        [Tone.orange, .pale].first { $0.ground == self }?.words
    }

    /// The same for words, and for signs without a ground: light yellow can only be read on
    /// something dark.
    var inWriting: Shade {
        ink == nil ? self : Shade(.black, dark: Color(hex: 0xFFB02E), glass: Color(hex: 0xFFC970))
    }
}

extension View {
    /// Gives a sign its colour. One for which that's a ground is dark on it, whatever is behind;
    /// it has to be one with a circle.
    @ViewBuilder
    func signed(in shade: Shade) -> some View {
        if let ink = shade.ink {
            symbolRenderingMode(.palette).foregroundStyle(ink, shade)
        } else {
            foregroundStyle(shade)
        }
    }
}

enum AttentionSymbol {
    /// The number of all that waits, whatever it is.
    static let queue = "tray.full.fill"
    static let calm = "checkmark.circle.fill"
}
